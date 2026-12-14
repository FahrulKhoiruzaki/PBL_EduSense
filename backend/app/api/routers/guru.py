import io
from datetime import date, datetime
from decimal import Decimal
from typing import Literal

from fastapi import APIRouter, Depends, File, Form, Query, Response, UploadFile
from fastapi.responses import StreamingResponse
from openpyxl import Workbook, load_workbook
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.api.deps import get_current_guru, get_now, get_settings_dep
from app.api.guru_access import (
    accessible_classes,
    get_class,
    get_student,
    require_mapel,
    require_read,
    require_subject,
    require_wali,
    taught_subject_ids,
)
from app.api.routers.notifications import notification_router
from app.core.config import Settings
from app.core.database import get_db
from app.core.errors import AppError, not_found
from app.models import (
    Absensi,
    Guru,
    KomponenPenilaian,
    MataPelajaran,
    Nilai,
    PeriodeAkademik,
    Siswa,
)
from app.models.base import MetodeInput, UserRole
from app.schemas.academic import (
    KlasifikasiRingkasanOut,
    MapelKelasOut,
    PeriodeOut,
    RaporKelasOut,
    RaporOut,
    RekapOut,
    RiwayatKelasOut,
)
from app.schemas.guru import (
    AbsensiManualIn,
    AktivitasOut,
    FinishOut,
    KelasDetailOut,
    KelasRingkasOut,
    NilaiBatchIn,
    NilaiCreatedOut,
    NilaiIn,
)
from app.schemas.parent import RiwayatItemOut
from app.services import (
    attendance_service,
    grading_service,
    guru_service,
    notification_service,
    parent_service,
    periods,
    scan_eval,
    scan_log_service,
)
from app.services.stats import STATUS_LABEL

router = APIRouter(prefix="/guru", tags=["guru"])
router.include_router(notification_router(UserRole.GURU))


@router.get("/classes", response_model=list[KelasRingkasOut])
def list_classes(
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    now: datetime = Depends(get_now),
) -> list[KelasRingkasOut]:
    return guru_service.class_summaries(db, accessible_classes(db, guru), now.date())


@router.get("/classes/{kode}", response_model=KelasDetailOut)
def class_detail(
    kode: str,
    periode_id: int | None = Query(default=None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    now: datetime = Depends(get_now),
) -> KelasDetailOut:
    kelas = get_class(db, kode)
    require_read(db, guru, kelas)
    periode = periods.resolve_period(db, periode_id)
    return guru_service.class_detail(db, kelas, now.date(), periode)


@router.put("/classes/{kode}/attendance/{siswa_id}", status_code=204)
def set_attendance(
    kode: str,
    siswa_id: int,
    body: AbsensiManualIn,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    now: datetime = Depends(get_now),
) -> Response:
    kelas = get_class(db, kode)
    require_mapel(db, guru, kelas)
    siswa = get_student(db, kelas, siswa_id)
    attendance_service.ensure_attendance_open(db, now)
    guru_service.set_manual_attendance(
        db, siswa=siswa, guru=guru, status=body.status, catatan=body.catatan, now=now
    )
    return Response(status_code=204)


@router.post("/classes/{kode}/attendance/finish", response_model=FinishOut)
def finish_attendance(
    kode: str,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    now: datetime = Depends(get_now),
) -> FinishOut:
    kelas = get_class(db, kode)
    require_mapel(db, guru, kelas)
    return FinishOut(jumlah_alpa=guru_service.finish_attendance(db, kelas, guru, now.date()))


def _component_for_grade(
    db: Session, guru: Guru, kelas, komponen_id: int, tanggal: date
) -> KomponenPenilaian:
    """Validasi komponen: aktif, mapel aktif dan berlaku untuk jenjang kelas, diajar guru ini,
    dan tanggal nilai berada di dalam periode komponen."""
    komponen = db.get(KomponenPenilaian, komponen_id)
    if komponen is None:
        raise AppError(422, "Komponen penilaian tidak ditemukan.",
                       errors={"komponen_id": "Pilih komponen penilaian yang tersedia."})
    require_subject(db, guru, kelas, komponen.mapel_id)
    if not komponen.aktif or not komponen.mapel.aktif:
        raise AppError(422, "Komponen penilaian ini sedang nonaktif.",
                       errors={"komponen_id": "Komponen penilaian ini sedang nonaktif."})
    if periods.class_level(kelas) not in komponen.mapel.tingkat:
        raise AppError(422, "Mata pelajaran ini tidak berlaku untuk jenjang kelas ini.",
                       errors={"komponen_id": "Mata pelajaran ini tidak berlaku untuk kelas ini."})
    periode = komponen.periode
    if not periode.contains(tanggal):
        message = (
            f"Tanggal harus di dalam {periode.label} "
            f"({periode.tanggal_mulai:%d-%m-%Y} s.d. {periode.tanggal_selesai:%d-%m-%Y})."
        )
        raise AppError(422, message, errors={"tanggal": message})
    return komponen


def _apply_grade(nilai: Nilai, body: NilaiIn, komponen: KomponenPenilaian) -> None:
    nilai.komponen_id = komponen.id
    nilai.jenis_ujian = (body.jenis_ujian or "").strip() or komponen.nama
    nilai.nilai = Decimal(str(round(body.nilai, 2)))
    nilai.tanggal = body.tanggal
    nilai.catatan_guru = (body.catatan_guru or "").strip() or None


@router.post("/classes/{kode}/grades", response_model=NilaiCreatedOut, status_code=201)
def create_grade(
    kode: str,
    body: NilaiIn,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> NilaiCreatedOut:
    kelas = get_class(db, kode)
    require_mapel(db, guru, kelas)
    siswa = get_student(db, kelas, body.siswa_id)
    komponen = _component_for_grade(db, guru, kelas, body.komponen_id, body.tanggal)

    nilai = Nilai(siswa_id=siswa.id, dicatat_oleh=guru.id)
    _apply_grade(nilai, body, komponen)
    db.add(nilai)
    db.flush()
    db.refresh(nilai)  # kolom periode/mapel/kategori diisi trigger database
    grading_service.recompute_for_grades(db, [(nilai.periode_id, siswa.id)])
    notification_service.notify(
        db,
        notification_service.wali_user_ids(db, kelas.wali_kelas_id, exclude_user_id=guru.user_id),
        "Nilai baru ditambahkan.",
        target="nilai",
        target_id=nilai.id,
    )
    notification_service.notify_parent_of_grade(db, siswa, komponen.mapel.nama, nilai.id)
    db.commit()
    return NilaiCreatedOut(id=nilai.id)


@router.post("/classes/{kode}/grades/batch", response_model=list[NilaiCreatedOut], status_code=201)
def create_grades_batch(
    kode: str,
    body: NilaiBatchIn,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> list[NilaiCreatedOut]:
    kelas = get_class(db, kode)
    require_mapel(db, guru, kelas)
    komponen = _component_for_grade(db, guru, kelas, body.komponen_id, body.tanggal)

    siswa_by_id = {s.id: s for s in kelas.siswa}
    created: list[tuple[Nilai, Siswa]] = []
    for item in body.nilai:
        siswa = siswa_by_id.get(item.siswa_id)
        if siswa is None:
            continue
        nilai = Nilai(siswa_id=siswa.id, dicatat_oleh=guru.id)
        nilai_obj = NilaiIn(
            siswa_id=siswa.id,
            komponen_id=komponen.id,
            jenis_ujian=body.jenis_ujian,
            nilai=item.nilai,
            tanggal=body.tanggal,
            catatan_guru=body.catatan_guru,
        )
        _apply_grade(nilai, nilai_obj, komponen)
        db.add(nilai)
        created.append((nilai, siswa))

    if not created:
        raise AppError(422, "Tidak ada nilai yang dapat disimpan.",
                       errors={"nilai": "Pastikan siswa terdaftar di kelas ini."})

    db.flush()
    mapel_nama = komponen.mapel.nama
    affected: list[tuple[int | None, int]] = []
    for nilai, siswa in created:
        db.refresh(nilai)
        affected.append((nilai.periode_id, siswa.id))
    grading_service.recompute_for_grades(db, affected)
    db.commit()

    for nilai, siswa in created:
        notification_service.notify_parent_of_grade(db, siswa, mapel_nama, nilai.id)

    return [NilaiCreatedOut(id=nilai.id) for nilai, _ in created]


def _parse_excel_grades(file: UploadFile) -> list[tuple[str | None, str | None, int | None, str | None]]:
    data = file.file.read()
    wb = load_workbook(io.BytesIO(data), data_only=True)
    ws = wb.active
    rows: list[tuple[str | None, str | None, int | None, str | None]] = []
    for row in ws.iter_rows(min_row=2, values_only=True):
        if not row or all(v is None for v in row):
            continue
        nis = str(row[0]).strip() if len(row) > 0 and row[0] is not None else None
        nama = str(row[1]).strip() if len(row) > 1 and row[1] is not None else None
        nilai_raw = row[2] if len(row) > 2 else None
        nilai: int | None = None
        if nilai_raw is not None:
            try:
                nilai = int(round(float(nilai_raw)))
            except (TypeError, ValueError):
                nilai = None
        keterangan = str(row[3]).strip() if len(row) > 3 and row[3] is not None else None
        rows.append((nis, nama, nilai, keterangan))
    return rows


@router.post("/classes/{kode}/grades/import-excel", response_model=list[NilaiCreatedOut], status_code=201)
def import_grades_excel(
    kode: str,
    file: UploadFile = File(...),
    komponen_id: int = Form(...),
    tanggal: date = Form(...),
    jenis_ujian: str | None = Form(default=None),
    catatan_guru: str | None = Form(default=None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> list[NilaiCreatedOut]:
    kelas = get_class(db, kode)
    require_mapel(db, guru, kelas)
    komponen = _component_for_grade(db, guru, kelas, komponen_id, tanggal)

    siswa_by_nis = {s.nis: s for s in kelas.siswa if s.nis}
    siswa_by_nama = {s.nama.lower(): s for s in kelas.siswa}

    parsed = _parse_excel_grades(file)
    if not parsed:
        raise AppError(422, "File Excel kosong atau format tidak dikenal.",
                       errors={"file": "Tidak ada data valid. Pastikan ada header NIS, Nama, Nilai."})

    created: list[tuple[Nilai, Siswa]] = []
    for nis, nama, nilai, keterangan in parsed:
        siswa = None
        if nis:
            siswa = siswa_by_nis.get(nis)
        if siswa is None and nama:
            siswa = siswa_by_nama.get(nama.lower())
        if siswa is None:
            continue
        if nilai is None or not (0 <= nilai <= 100):
            continue

        nilai_obj = Nilai(siswa_id=siswa.id, dicatat_oleh=guru.id)
        _apply_grade(
            nilai_obj,
            NilaiIn(
                siswa_id=siswa.id,
                komponen_id=komponen.id,
                jenis_ujian=jenis_ujian,
                nilai=nilai,
                tanggal=tanggal,
                catatan_guru=(catatan_guru or "") + (" " + keterangan if keterangan else ""),
            ),
            komponen,
        )
        db.add(nilai_obj)
        created.append((nilai_obj, siswa))

    if not created:
        raise AppError(422, "Tidak ada siswa yang cocok dengan data Excel.",
                       errors={"file": "Pastikan NIS atau Nama siswa sesuai dengan kelas ini."})

    db.flush()
    mapel_nama = komponen.mapel.nama
    affected: list[tuple[int | None, int]] = []
    for nilai, siswa in created:
        db.refresh(nilai)
        affected.append((nilai.periode_id, siswa.id))
    grading_service.recompute_for_grades(db, affected)
    db.commit()

    for nilai, siswa in created:
        notification_service.notify_parent_of_grade(db, siswa, mapel_nama, nilai.id)

    return [NilaiCreatedOut(id=nilai.id) for nilai, _ in created]


@router.get("/classes/{kode}/grades/template-excel")
def download_grade_template(
    kode: str,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
):
    """Mengunduh template Excel nilai kelas. Sheet berisi NIS dan Nama siswa; kolom Nilai dan
    Keterangan dibiarkan kosong untuk diisi guru."""
    kelas = get_class(db, kode)
    require_mapel(db, guru, kelas)

    wb = Workbook()
    ws = wb.active
    ws.title = "Template Nilai"
    ws.append(["NIS", "Nama", "Nilai", "Keterangan"])

    for siswa in sorted(kelas.siswa, key=lambda s: s.nama):
        ws.append([siswa.nis or "", siswa.nama, None, None])

    buffer = io.BytesIO()
    wb.save(buffer)
    buffer.seek(0)

    filename = f"template_nilai_{kode}.xlsx"
    return StreamingResponse(
        buffer,
        media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        headers={"Content-Disposition": f"attachment; filename={filename}"},
    )


RECAP_FILENAME = {
    "absensi": "rekap_absensi",
    "akurasi": "rekap_akurasi",
    "lengkap": "rekap_lengkap",
}


def _recap_sheet(wb: Workbook, title: str):
    """Lembar pertama memakai sheet aktif bawaan, lembar berikutnya ditambahkan."""
    active = wb.active
    if len(wb.worksheets) == 1 and active.max_row == 1 and active.max_column == 1:
        active.title = title
        return active
    return wb.create_sheet(title)


def _attendance_rows(db: Session, kelas, day: date) -> dict:
    ids = [s.id for s in kelas.siswa]
    if not ids:
        return {}
    return {
        siswa_id: (status, waktu, metode, catatan)
        for siswa_id, status, waktu, metode, catatan in db.execute(
            select(
                Absensi.siswa_id,
                Absensi.status,
                Absensi.waktu,
                Absensi.metode_input,
                Absensi.catatan,
            ).where(Absensi.siswa_id.in_(ids), Absensi.tanggal == day)
        )
    }


def _write_attendance_sheet(ws, kelas, rows: dict) -> None:
    ws.append(["NIS", "Nama", "Status", "Waktu", "Metode", "Catatan"])
    for siswa in sorted(kelas.siswa, key=lambda s: s.nama):
        status, waktu, metode, catatan = rows.get(siswa.id, (None, None, None, None))
        ws.append(
            [
                siswa.nis or "",
                siswa.nama,
                STATUS_LABEL[status] if status else "Belum diabsen",
                f"{waktu:%H:%M}" if waktu else "",
                "Wajah" if metode is MetodeInput.FACE_RECOGNITION else "Manual" if metode else "",
                catatan or "",
            ]
        )


def _write_scan_log_sheet(ws, entries: list[dict[str, str]]) -> None:
    """Satu baris per percobaan pindai, termasuk yang gagal dan yang belum berlabel."""
    ws.append(["Tanggal", "Waktu", "Hasil", "Nama", "Skor", "Sumber", "Label Uji"])
    for row in entries:
        stamp = row.get("waktu", "").strip()
        date_text = time_text = ""
        if stamp:
            try:
                parsed = datetime.fromisoformat(stamp)
            except ValueError:
                date_text = stamp
            else:
                date_text = parsed.date().isoformat()
                time_text = f"{parsed:%H:%M:%S}"

        skor_text = row.get("skor", "").strip()
        try:
            skor: float | str | None = float(skor_text) if skor_text else None
        except ValueError:
            skor = skor_text

        ws.append(
            [
                date_text,
                time_text,
                row.get("hasil", "").strip(),
                row.get("nama", "").strip(),
                skor,
                row.get("sumber", "").strip(),
                row.get("uji", "").strip(),
            ]
        )


@router.get("/classes/{kode}/attendance/recap-excel")
def download_attendance_recap(
    kode: str,
    tanggal: date | None = Query(default=None),
    bagian: Literal["absensi", "akurasi", "lengkap"] = Query(default="absensi"),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    now: datetime = Depends(get_now),
    settings: Settings = Depends(get_settings_dep),
):
    """Mengunduh rekap absensi kelas dalam format Excel.

    `bagian` menentukan isi berkas: `absensi` (bawaan, satu tanggal), `akurasi` (log semua
    pemindaian kelas ini), atau `lengkap` (keduanya). Lembar akurasi hanya memuat baris log
    mentah; metrik TP/TN/FP/FN dihitung terpisah lewat `scripts/scan_metrics.py`. Semua siswa
    kelas ikut tercantum agar guru bisa melihat yang belum diabsen. Tanpa parameter
    `tanggal`, rekap memakai tanggal hari ini menurut zona waktu sekolah.
    """
    kelas = get_class(db, kode)
    require_read(db, guru, kelas)
    day = tanggal or now.date()

    wb = Workbook()
    if bagian in {"absensi", "lengkap"}:
        ws = _recap_sheet(wb, "Rekap Absensi")
        _write_attendance_sheet(ws, kelas, _attendance_rows(db, kelas, day))

    if bagian in {"akurasi", "lengkap"}:
        path = scan_log_service.log_path(settings)
        entries = scan_eval.rows_for_class(scan_eval.read_log(path), kode)
        _write_scan_log_sheet(_recap_sheet(wb, "Log Pemindaian"), entries)

    buffer = io.BytesIO()
    wb.save(buffer)
    buffer.seek(0)

    filename = f"{RECAP_FILENAME[bagian]}_{kode}_{day.isoformat()}.xlsx"
    return StreamingResponse(
        buffer,
        media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        headers={"Content-Disposition": f"attachment; filename={filename}"},
    )


def _grade_for_update(db: Session, guru: Guru, grade_id: int):
    nilai = db.get(Nilai, grade_id)
    siswa = db.get(Siswa, nilai.siswa_id) if nilai else None
    if nilai is None or siswa is None:
        raise not_found("Nilai tidak ditemukan.")
    kelas = siswa.kelas
    require_subject(db, guru, kelas, nilai.mapel_id)
    return nilai, kelas


@router.put("/grades/{grade_id}", status_code=204)
def update_grade(
    grade_id: int,
    body: NilaiIn,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> Response:
    nilai, kelas = _grade_for_update(db, guru, grade_id)
    siswa = get_student(db, kelas, body.siswa_id)
    komponen = _component_for_grade(db, guru, kelas, body.komponen_id, body.tanggal)

    before = (nilai.periode_id, nilai.siswa_id)
    nilai.siswa_id = siswa.id
    _apply_grade(nilai, body, komponen)
    db.flush()
    db.refresh(nilai)
    grading_service.recompute_for_grades(db, [before, (nilai.periode_id, nilai.siswa_id)])
    db.commit()
    return Response(status_code=204)


@router.delete("/grades/{grade_id}", status_code=204)
def delete_grade(
    grade_id: int,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> Response:
    nilai, _ = _grade_for_update(db, guru, grade_id)
    affected = (nilai.periode_id, nilai.siswa_id)
    db.delete(nilai)
    db.flush()
    grading_service.recompute_for_grades(db, [affected])
    db.commit()
    return Response(status_code=204)


# Periode, mata pelajaran, rekap, dan klasifikasi


@router.get("/periods", response_model=list[PeriodeOut])
def list_periods(
    _: Guru = Depends(get_current_guru), db: Session = Depends(get_db)
) -> list[PeriodeOut]:
    return [periods.period_out(p) for p in periods.ordered_periods(db)]


@router.get("/classes/{kode}/subjects", response_model=list[MapelKelasOut])
def class_subjects(
    kode: str,
    periode_id: int | None = Query(default=None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> list[MapelKelasOut]:
    """Mapel aktif yang berlaku untuk jenjang kelas, dengan komponen periode yang dipilih.

    `boleh_input` menandai mapel yang diajar guru ini di kelas ini. Wali kelas melihat semua mapel
    kelasnya (mode lihat).
    """
    kelas = get_class(db, kode)
    require_read(db, guru, kelas)
    periode = periods.resolve_period(db, periode_id)
    taught = taught_subject_ids(db, guru, kelas)
    level = periods.class_level(kelas)
    subjects = [
        m
        for m in db.scalars(select(MataPelajaran).order_by(MataPelajaran.urutan, MataPelajaran.nama))
        if level in m.tingkat and (m.aktif or m.id in taught)
    ]
    components: dict[int, list[KomponenPenilaian]] = {}
    if periode is not None:
        for k in db.scalars(
            select(KomponenPenilaian)
            .where(KomponenPenilaian.periode_id == periode.id)
            .order_by(KomponenPenilaian.urutan, KomponenPenilaian.id)
        ):
            components.setdefault(k.mapel_id, []).append(k)
    is_wali = kelas.wali_kelas_id == guru.id
    return [
        MapelKelasOut(
            mapel_id=m.id, kode=m.kode, nama=m.nama, jenis=m.jenis,
            boleh_input=m.id in taught and m.aktif,
            komponen=grading_service.component_summaries(components.get(m.id, [])),
        )
        for m in subjects
        if m.id in taught or is_wali
    ]


@router.get("/classes/{kode}/recap", response_model=RekapOut)
def class_recap(
    kode: str,
    mapel_id: int = Query(),
    periode_id: int | None = Query(default=None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> RekapOut:
    kelas = get_class(db, kode)
    require_read(db, guru, kelas)
    periode = periods.resolve_period(db, periode_id)
    if periode is None:
        raise AppError(409, periods_note())
    mapel = db.get(MataPelajaran, mapel_id)
    if mapel is None:
        raise not_found("Mata pelajaran tidak ditemukan.")
    if kelas.wali_kelas_id != guru.id:
        require_subject(db, guru, kelas, mapel.id)
    return grading_service.recap(db, kelas, periode, mapel)


@router.get("/classes/{kode}/classification", response_model=KlasifikasiRingkasanOut)
def class_classification(
    kode: str,
    periode_id: int | None = Query(default=None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> KlasifikasiRingkasanOut:
    kelas = get_class(db, kode)
    require_read(db, guru, kelas)
    return grading_service.summary(db, periods.resolve_period(db, periode_id), [kelas])


def _visible_subjects(db: Session, guru: Guru, kelas) -> set[int] | None:
    """Wali kelas memantau semua mapel kelasnya (lihat saja); guru mapel hanya mapel yang
    ditugaskan kepadanya di kelas itu."""
    return None if kelas.wali_kelas_id == guru.id else taught_subject_ids(db, guru, kelas)


def _assignment_cutoff(db: Session, guru: Guru, siswa: Siswa, kelas) -> date | None:
    """Batas awal riwayat nilai untuk guru mapel.

    Penugasan guru mapel (MapelGuru) tidak mencatat periode, sehingga semester pertama guru
    mengampu siswa tidak bisa ditentukan dari penugasan. Fallback paling aman: hanya periode
    sejak guru ini pertama kali mencatat nilai untuk siswa itu (kolom `dicatat_oleh`). Ini lebih
    ketat daripada batas penugasan sesungguhnya: guru tidak pernah melihat riwayat sebelumnya.
    None = tidak ada batas (wali kelas; guru mapel yang belum pernah mencatat nilai siswa itu
    mendapat riwayat kosong karena semua periode berada setelah batas tak terhingga).
    """
    if kelas.wali_kelas_id == guru.id:
        return None
    first = db.scalar(
        select(func.min(PeriodeAkademik.tanggal_mulai))
        .join(Nilai, Nilai.periode_id == PeriodeAkademik.id)
        .where(Nilai.siswa_id == siswa.id, Nilai.dicatat_oleh == guru.id)
    )
    if first is None:
        # Guru belum pernah mencatat nilai siswa ini: riwayat kosong (paling ketat).
        return date.max
    return first


@router.get("/classes/{kode}/report", response_model=RaporKelasOut)
def class_report(
    kode: str,
    periode_id: int | None = Query(default=None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> RaporKelasOut:
    """Rekap nilai akhir dan status kelengkapan semua siswa x mapel di kelas."""
    kelas = get_class(db, kode)
    require_read(db, guru, kelas)
    return grading_service.class_report(
        db, kelas, periods.resolve_period(db, periode_id), _visible_subjects(db, guru, kelas)
    )


@router.get("/classes/{kode}/students/{siswa_id}/history", response_model=list[RiwayatItemOut])
def student_history(
    kode: str,
    siswa_id: int,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    now: datetime = Depends(get_now),
) -> list[RiwayatItemOut]:
    """Riwayat nilai, kehadiran, dan klasifikasi siswa (sama dengan riwayat di portal orang tua);
    guru mapel hanya melihat nilai mapel yang diampunya."""
    kelas = get_class(db, kode)
    require_read(db, guru, kelas)
    siswa = get_student(db, kelas, siswa_id)
    return parent_service.history(db, siswa, now.date(), _visible_subjects(db, guru, kelas))


@router.get("/classes/{kode}/students/{siswa_id}/report", response_model=RaporOut)
def student_report(
    kode: str,
    siswa_id: int,
    periode_id: int | None = Query(default=None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> RaporOut:
    kelas = get_class(db, kode)
    require_read(db, guru, kelas)
    siswa = get_student(db, kelas, siswa_id)
    return grading_service.student_report(
        db, siswa, periods.resolve_period(db, periode_id), _visible_subjects(db, guru, kelas),
        earliest=_assignment_cutoff(db, guru, siswa, kelas),
    )


@router.get("/classes/{kode}/report/history", response_model=RiwayatKelasOut)
def class_report_history(
    kode: str,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> RiwayatKelasOut:
    """Riwayat rata-rata nilai kelas per periode (terlama dulu) — hanya wali kelas.

    Guru mapel hanya melihat periode aktif pada halaman kelasnya (tanpa riwayat semester).
    """
    kelas = get_class(db, kode)
    require_wali(guru, kelas)
    return grading_service.class_history(db, kelas, None)


def periods_note() -> str:
    return grading_service.NO_PERIOD_NOTE


@router.get("/activities", response_model=list[AktivitasOut])
def list_activities(
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    now: datetime = Depends(get_now),
) -> list[AktivitasOut]:
    return guru_service.recent_activities(db, accessible_classes(db, guru), now=now)
