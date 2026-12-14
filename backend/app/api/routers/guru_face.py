from datetime import datetime

from fastapi import APIRouter, Depends, File, Form, Request, UploadFile
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.api.deps import get_current_guru, get_embedder, get_now, get_settings_dep
from app.api.guru_access import get_class, get_student, require_mapel, require_wali
from app.core.config import Settings
from app.core.database import get_db
from app.core.errors import AppError, conflict
from app.models import Guru, Siswa, WajahSiswa
from app.schemas.face import FaceEnrollOut, FaceScanOut, FaceStatusOut
from app.services import attendance_service, scan_log_service
from app.services.face_service import accepted_match, find_best_match, rank_matches
from app.services.ml_service import (
    FACENET_MODEL_VERSION,
    FaceEmbedder,
    FaceError,
    InvalidEmbedding,
    InvalidImage,
    NoFaceDetected,
    parse_device_embedding,
)

router = APIRouter(prefix="/guru/classes", tags=["guru-face"])

IMAGE_ERROR = "Berkas harus berupa gambar JPEG, PNG, atau WebP yang valid."


def _read_upload(foto: UploadFile, request: Request, settings: Settings) -> bytes:
    declared = request.headers.get("content-length")
    # Toleransi kecil untuk pembungkus multipart.
    if declared and declared.isdigit() and int(declared) > settings.max_upload_bytes + 4096:
        raise AppError(413, "Ukuran foto terlalu besar.")

    data = foto.file.read(settings.max_upload_bytes + 1)
    if len(data) > settings.max_upload_bytes:
        raise AppError(413, "Ukuran foto terlalu besar.")
    if not data:
        raise AppError(422, "Data yang dikirim tidak valid.", errors={"foto": IMAGE_ERROR})
    return data


def _embed(embedder: FaceEmbedder, data: bytes) -> list[float] | None:
    """Embedding wajah, atau None bila tidak ada wajah. Berkas bukan gambar -> 422."""
    try:
        return embedder.embed(data)
    except InvalidImage:
        raise AppError(422, "Data yang dikirim tidak valid.", errors={"foto": IMAGE_ERROR}) from None
    except NoFaceDetected:
        return None
    except FaceError:
        return None


def _resolve_embedding(
    *,
    foto: UploadFile | None,
    embedding: str | None,
    model_version: str | None,
    embedder: FaceEmbedder,
    request: Request,
    settings: Settings,
) -> tuple[list[float] | None, str]:
    """Embedding wajah dan `model_version`-nya, dari salah satu dari dua sumber.

    * `embedding` (JSON, 512 angka) = dihitung aplikasi di HP dengan model TFLite. Foto tidak
      pernah dikirim. `model_version` wajib sama dengan versi FaceNet backend.
    * `foto` = server yang menghitung (jalur lama; dipakai web atau bila model HP belum ada).

    Mengembalikan (None, versi) bila foto tidak berisi wajah. Masukan yang salah -> 422.
    """
    if embedding is not None:
        if model_version != FACENET_MODEL_VERSION:
            raise AppError(
                422,
                "Data yang dikirim tidak valid.",
                errors={"model_version": f"Harus {FACENET_MODEL_VERSION}."},
            )
        try:
            return parse_device_embedding(embedding), FACENET_MODEL_VERSION
        except InvalidEmbedding as exc:
            raise AppError(
                422, "Data yang dikirim tidak valid.", errors={"embedding": str(exc)}
            ) from None

    if foto is None:
        # Pesan sama dengan validasi bawaan FastAPI saat `foto` masih wajib (kontrak lama).
        raise AppError(422, "Data yang dikirim tidak valid.", errors={"foto": "Kolom ini wajib diisi."})
    return _embed(embedder, _read_upload(foto, request, settings)), embedder.model_version


def _photo_count(db: Session, siswa_id: int) -> int:
    return db.scalar(select(func.count()).select_from(WajahSiswa).where(WajahSiswa.siswa_id == siswa_id)) or 0


@router.post("/{kode}/attendance/face", response_model=FaceScanOut)
def scan_face(
    kode: str,
    request: Request,
    foto: UploadFile | None = File(None),
    embedding: str | None = Form(None),
    model_version: str | None = Form(None),
    uji: str | None = Form(None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings_dep),
    embedder: FaceEmbedder = Depends(get_embedder),
    now: datetime = Depends(get_now),
) -> FaceScanOut:
    """Mengenali wajah dan langsung mencatat hadir bila cocok.

    Hasil bisnis dikembalikan dengan status 200 dan field `hasil`, sehingga aplikasi dapat
    menampilkan layar yang sesuai tanpa menganggapnya galat jaringan.

    `uji` adalah label kebenaran opsional dari penguji (nama siswa asli atau "impostor") yang
    ikut ditulis ke log pemindaian untuk menghitung akurasi di lapangan.
    """
    kelas = get_class(db, kode)
    require_mapel(db, guru, kelas)
    attendance_service.ensure_attendance_open(db, now)
    sumber = "embedding" if embedding is not None else "foto"

    def respond(out: FaceScanOut, *, skor: float | None = None) -> FaceScanOut:
        # Dicatat di satu tempat agar semua hasil (termasuk tidak dikenali dan duplikat)
        # masuk log evaluasi. `skor` dipakai untuk mencatat kemiripan terbaik pada
        # pemindaian yang ditolak, sehingga ambang batas bisa dikalibrasi dari log.
        scan_log_service.log_scan(
            settings,
            now=now,
            hasil=out.hasil,
            kode=out.kode,
            siswa_id=out.siswa_id,
            nama=out.nama,
            kelas=out.kelas,
            nis=out.nis,
            skor=out.Kecocokan if skor is None else skor,
            status=out.status,
            sumber=sumber,
            uji=uji,
        )
        return out

    not_recognized = FaceScanOut(
        hasil="tidak_dikenali",
        kode="FaceNotRecognized",
        pesan="Wajah belum terdaftar. Minta wali kelas mendaftarkan wajah siswa.",
    )

    vector, version = _resolve_embedding(
        foto=foto,
        embedding=embedding,
        model_version=model_version,
        embedder=embedder,
        request=request,
        settings=settings,
    )
    if vector is None:
        return respond(not_recognized)

    ranked = rank_matches(db, vector, model_version=version)
    match = accepted_match(
        ranked,
        threshold=settings.face_match_threshold,
        min_margin=settings.face_min_margin,
    )
    # Kemiripan terbaik tetap dicatat walau ditolak, agar ambang batas bisa disetel.
    best_score = ranked[0].similarity if ranked else None
    if match is None:
        # Ada wajah terdaftar dengan versi model lain -> tidak akan pernah cocok dengan
        # versi ini. Beri pesan jelas agar tidak terkesan "hilang" setelah didaftarkan.
        stale = db.scalar(
            select(func.count()).select_from(WajahSiswa).where(
                WajahSiswa.model_version != version
            )
        )
        if stale:
            return respond(
                FaceScanOut(
                    hasil="tidak_dikenali",
                    kode="FaceNotRecognized",
                    pesan="Wajah terdaftar dengan versi model lama. "
                    "Minta wali kelas menghapus lalu mendaftarkan ulang wajah siswa.",
                ),
                skor=best_score,
            )
        return respond(not_recognized, skor=best_score)

    siswa = db.get(Siswa, match.siswa_id)
    if siswa is None:
        return respond(not_recognized, skor=best_score)
    if siswa.kelas_id != kelas.id:
        # Identitas siswa kelas lain sengaja tidak dibuka.
        return respond(
            FaceScanOut(
                hasil="kelas_lain",
                kode="FaceOtherClass",
                pesan="Siswa ini terdaftar di kelas lain.",
            ),
            skor=best_score,
        )

    result = attendance_service.mark_present_by_face(
        db,
        siswa_id=siswa.id,
        guru_id=guru.id,
        now=now,
        late_limit=attendance_service.get_late_limit(db),
    )
    if isinstance(result, attendance_service.AlreadyPresent):
        return respond(
            FaceScanOut(
                hasil="duplikat",
                kode="FaceDuplicate",
                pesan="Siswa sudah tercatat hadir hari ini.",
                siswa_id=siswa.id,
                nama=siswa.nama,
                kelas=kelas.nama_kelas,
                waktu=str(result.waktu) if result.waktu else None,
                nis=siswa.nis,
                Kecocokan=round(match.similarity, 4),
            )
        )

    return respond(
        FaceScanOut(
            hasil="cocok",
            siswa_id=siswa.id,
            nama=siswa.nama,
            kelas=kelas.nama_kelas,
            waktu=str(result.waktu),
            status=result.status.value,
            nis=siswa.nis,
            Kecocokan=round(match.similarity, 4),
        )
    )


@router.post("/{kode}/students/{siswa_id}/face", response_model=FaceEnrollOut, status_code=201)
def enroll_face(
    kode: str,
    siswa_id: int,
    request: Request,
    foto: UploadFile | None = File(None),
    embedding: str | None = Form(None),
    model_version: str | None = Form(None),
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings_dep),
    embedder: FaceEmbedder = Depends(get_embedder),
) -> FaceEnrollOut:
    kelas = get_class(db, kode)
    require_wali(guru, kelas)
    siswa = get_student(db, kelas, siswa_id)

    vector, version = _resolve_embedding(
        foto=foto,
        embedding=embedding,
        model_version=model_version,
        embedder=embedder,
        request=request,
        settings=settings,
    )
    if vector is None:
        raise AppError(
            422,
            "Wajah tidak terdeteksi pada foto. Pastikan wajah terlihat jelas.",
            errors={"foto": "Wajah tidak terdeteksi."},
        )

    if _photo_count(db, siswa.id) >= settings.face_max_photos_per_student:
        raise conflict(
            f"Foto wajah siswa sudah mencapai batas {settings.face_max_photos_per_student}. "
            "Hapus pendaftaran wajah yang lama terlebih dahulu.",
            code="FaceLimitReached",
        )

    other = find_best_match(
        db,
        vector,
        model_version=version,
        threshold=settings.face_match_threshold,
    )
    if other is not None and other.siswa_id != siswa.id:
        raise conflict(
            "Wajah ini sudah terdaftar atas nama siswa lain.", code="FaceAlreadyEnrolled"
        )

    db.add(
        WajahSiswa(
            siswa_id=siswa.id,
            embedding=vector,
            model_version=version,
            didaftarkan_oleh=guru.id,
        )
    )
    db.commit()
    return FaceEnrollOut(
        siswa_id=siswa.id,
        jumlah_foto=_photo_count(db, siswa.id),
        model_version=version,
    )


@router.get("/{kode}/students/{siswa_id}/face", response_model=FaceStatusOut)
def face_status(
    kode: str,
    siswa_id: int,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings_dep),
) -> FaceStatusOut:
    kelas = get_class(db, kode)
    require_wali(guru, kelas)
    siswa = get_student(db, kelas, siswa_id)
    return FaceStatusOut(
        siswa_id=siswa.id,
        jumlah_foto=_photo_count(db, siswa.id),
        maksimum=settings.face_max_photos_per_student,
    )


@router.delete("/{kode}/students/{siswa_id}/face", status_code=204)
def reset_face(
    kode: str,
    siswa_id: int,
    guru: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
) -> None:
    kelas = get_class(db, kode)
    require_wali(guru, kelas)
    siswa = get_student(db, kelas, siswa_id)
    for row in db.scalars(select(WajahSiswa).where(WajahSiswa.siswa_id == siswa.id)):
        db.delete(row)
    db.commit()
