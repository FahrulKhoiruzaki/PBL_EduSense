#!/usr/bin/env python
"""Impor "Rekap Nilai 6A/6B/6C" (84 siswa, 3 mapel, 4 tingkat = 1008 nilai) ke database demo.

    python -m scripts.import_rekap_nilai                 # dry-run: validasi + rencana, tidak menulis
    python -m scripts.import_rekap_nilai --apply --yes   # tulis dalam SATU transaksi

IDEMPOTEN: setiap baris dicari dengan kunci alaminya (tahun ajaran+semester, nama kelas, email,
NIS, (periode,mapel,nama komponen), (siswa,komponen), (siswa,tanggal)) dan hanya dibuat bila
belum ada. Menjalankan ulang tidak menduplikasi dan tidak menimpa perubahan pengguna.

YANG DIIMPOR DARI EXCEL (sumber kebenaran, tidak boleh diubah/dibulatkan sembarangan):
  84 siswa dengan nama persis seperti workbook, kelas sesuai nama sheet, dan 12 nilai per siswa
  (Bahasa Indonesia / Matematika / Bahasa Inggris x Kelas 3,4,5,6).

PEMETAAN RIWAYAT NILAI (dipilih agar TIDAK menduplikasi nilai tahunan ke ganjil+genap):
  Kelas 3 -> 2023/2024 semester 2 (Genap)   | Kelas 4 -> 2024/2025 semester 2
  Kelas 5 -> 2025/2026 semester 2 (Genap)   | Kelas 6 -> 2026/2027 semester 1 (Ganjil, AKTIF)
  Satu periode per tingkat, memakai semester tempat rapor tahunan diterbitkan. Rentang tanggal
  mengikuti konvensi scripts/seed_akademik.py sehingga tidak tumpang tindih (EXCLUDE constraint).

DATA DUMMY (fiktif, seed tetap, tidak menimpa data Excel): kelas 6B/6C, 4 guru + wali + mapel_guru,
84 orang tua + akunnya (siswa.orang_tua_id NOT NULL), absensi, dan aturan klasifikasi per periode.
Lewati dengan --skip-dummy / --skip-attendance.

FACE RECOGNITION TIDAK DISENTUH: skrip ini tidak pernah membaca, menulis, atau mengacu ke tabel
wajah_siswa maupun MetodeInput.FACE_RECOGNITION. Jumlah baris wajah_siswa diperiksa 0 sebelum dan
sesudah, dan impor dibatalkan bila tidak 0.

BATASAN YANG DILAPORKAN, DISEMBUNYIKAN: kolom nilai bertipe numeric(5,2) sedangkan 56 dari 1008
nilai sumber berpresisi 3 desimal (mis. 82.125). Nilai itu disimpan ROUND_HALF_UP ke 2 desimal —
sama dengan pembulatan yang dilakukan aplikasi di setiap jalur tampil (grading_service.q2), jadi
tidak ada informasi yang hilang bagi pengguna. Semua pasangan "eksak vs tersimpan" dicatat ke
laporan lokal. Skrip ini TIDAK mengubah struktur database.
"""

from __future__ import annotations

import argparse
import csv
import json
import random
import subprocess
import sys
from collections import Counter
from datetime import date, time, timedelta
from decimal import Decimal
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[1]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from sqlalchemy import bindparam, func, select, text  # noqa: E402
from sqlalchemy.dialects.postgresql import insert as pg_insert  # noqa: E402
from sqlalchemy.orm import Session  # noqa: E402

from app.core.config import get_settings  # noqa: E402
from app.core.database import build_engine, build_session_factory  # noqa: E402
from app.models import (  # noqa: E402
    Absensi,
    AturanKlasifikasi,
    Guru,
    Kelas,
    KomponenPenilaian,
    MapelGuru,
    MataPelajaran,
    Nilai,
    OrangTua,
    PengaturanSekolah,
    PeriodeAkademik,
    Siswa,
    User,
)
from app.models.base import KategoriNilai, MetodeInput, StatusAbsensi, UserRole  # noqa: E402
from app.services import grading_service  # noqa: E402
from app.services.auth_service import create_user, find_user_by_email  # noqa: E402
from app.services.grading_service import q2  # noqa: E402

# --------------------------------------------------------------------------- konfigurasi impor

DOMAIN = "sdn02.test"
DEMO_PASSWORD = "Password123"  # sama dengan scripts/seed_akademik.py; hanya untuk demo lokal
RANDOM_SEED = 20261207  # seed tetap agar data dummy bisa direproduksi

DEFAULT_WORKBOOK = BACKEND_DIR.parent / "Rekap_Nilai_6A_6B_6C.xlsx"
DEFAULT_REPORT_DIR = Path.home() / "edusense_demo_import"

CLASSES = ("6A", "6B", "6C")
ROMBEL_DIGIT = {"6A": "1", "6B": "2", "6C": "3"}
LEVELS = (3, 4, 5, 6)

# Excel -> kode mata_pelajaran yang sudah ada di database (jangan membuat mapel baru).
SUBJECT_TO_KODE = {
    "Bahasa Indonesia": "BIN",
    "Matematika": "MTK",
    "Bahasa Inggris": "BING",
}
# Konvensi kategori sama dengan scripts/seed_akademik.py: Literasi dari Bahasa Indonesia,
# Numerasi dari Matematika; mapel lain tidak ikut klasifikasi.
KATEGORI_MAP = {"BIN": KategoriNilai.LITERASI, "MTK": KategoriNilai.NUMERASI, "BING": None}

# tingkat -> (tahun_ajaran, semester). Semester 2 = tempat rapor tahunan diterbitkan untuk tahun
# ajaran yang sudah selesai; tingkat 6 memakai semester 1 tahun ajaran berjalan (periode aktif).
LEVEL_TO_PERIOD = {
    3: ("2023/2024", 2),
    4: ("2024/2025", 2),
    5: ("2025/2026", 2),
    6: ("2026/2027", 1),
}
ACTIVE_PERIOD = ("2026/2027", 1)
# Rentang tanggal mengikuti konvensi scripts/seed_akademik.py (ganjil 13 Jul-20 Des,
# genap 5 Jan-20 Jun) sehingga antar-periode tidak tumpang tindih.
PERIOD_DATES = {
    ("2023/2024", 2): (date(2024, 1, 5), date(2024, 6, 20)),
    ("2024/2025", 2): (date(2025, 1, 5), date(2025, 6, 20)),
    ("2025/2026", 2): (date(2026, 1, 5), date(2026, 6, 20)),
    ("2026/2027", 1): (date(2026, 7, 13), date(2026, 12, 20)),
}

# Guru DUMMY (fiktif). Email/NIP dipilih agar tidak bentrok dengan akun yang sudah ada.
# (kunci email, nama, NIP 18 digit, kelas wali, jabatan)
TEACHERS = (
    ("dewi", "Bu Dewi Anggraini", "198703152011012004", "6A", "Wali Kelas 6A"),
    ("rani", "Bu Rani Puspita", "199105202014032005", "6B", "Wali Kelas 6B"),
    ("hendra", "Pak Hendra Kusuma", "198411092009021006", "6C", "Wali Kelas 6C"),
    ("intan", "Bu Intan Permatasari", "199308142016032007", None, "Guru Bahasa Inggris"),
)
# Wali kelas mengajar Bahasa Indonesia + Matematika di kelasnya; Bahasa Inggris guru tersendiri.
WALI_SUBJECTS = ("BIN", "MTK")
LANGUAGE_TEACHER_KEY = "intan"
LANGUAGE_SUBJECT = "BING"

# Aturan klasifikasi DEMO (bukan ketetapan sekolah); hanya dibuat bila periode belum punya aturan.
DEMO_RULE = ("rata_rata", Decimal(80), Decimal(65))

ATTENDANCE_DAYS_ACTIVE = 45  # hari sekolah terakhir pada periode aktif
ATTENDANCE_DAYS_PAST = 20  # hari sekolah terakhir pada tiap periode lampau

HP_PREFIX = (
    "0811", "0812", "0813", "0815", "0816", "0817", "0818", "0819", "0821", "0822",
    "0823", "0831", "0832", "0838", "0851", "0852", "0853", "0855", "0856", "0857",
    "0858", "0877", "0878", "0881", "0882", "0883", "0884", "0885", "0886", "0887",
    "0888", "0889", "0895", "0896", "0897", "0898", "0899",
)
FATHER_NAMES = (
    "Slamet", "Agus", "Bambang", "Heri", "Joko", "Sutrisno", "Wahyu", "Eko", "Dwi",
    "Tri", "Budi", "Sugeng", "Rudi", "Yanto", "Nanang", "Fajar", "Galih", "Iwan",
    "Sunarto", "Bagus",
)
MOTHER_NAMES = (
    "Sri", "Wati", "Siti", "Rini", "Yuni", "Endang", "Nur", "Ayu", "Lestari",
    "Mulyani", "Rahayu", "Susanti", "Wulan", "Fitri", "Retno", "Indah", "Warsiti",
    "Ngatiyem", "Sumarni", "Triana",
)
FAMILY_NAMES = (
    "Wijaya", "Santoso", "Pratama", "Kusuma", "Nugroho", "Setiawan", "Hidayat",
    "Saputra", "Purnama", "Utama", "Maulana", "Ramadhan", "Halim", "Wibowo",
    "Handoko", "Susilo", "Mardiansyah", "Ardiansyah", "Pangestu", "Hartanto",
)
ATTENDANCE_NOTES = {
    StatusAbsensi.IZIN: "Izin keperluan keluarga.",
    StatusAbsensi.SAKIT: "Sakit, surat dari orang tua.",
    StatusAbsensi.ALPA: "Tanpa keterangan.",
}


class ConflictError(RuntimeError):
    """Data lama bentrok dengan sumber dan tidak boleh ditimpa secara diam-diam."""


# --------------------------------------------------------------------------- laporan & utilitas


class Report:
    def __init__(self) -> None:
        self.counts: Counter[str] = Counter()
        self.notes: list[str] = []
        self.conflicts: list[str] = []
        self.rounding: list[tuple[str, str, str, str, str]] = []

    def bump(self, key: str, amount: int = 1) -> None:
        self.counts[key] += amount

    def note(self, message: str) -> None:
        if message not in self.notes:
            self.notes.append(message)

    def conflict(self, message: str) -> None:
        self.conflicts.append(message)

    def as_dict(self) -> dict:
        return {
            "counts": dict(sorted(self.counts.items())),
            "notes": self.notes,
            "conflicts": self.conflicts,
            "rounding_adjusted": len(self.rounding),
        }


def nis_for(kelas: str, nomor: int) -> str:
    """NIS deterministik mengikuti pola scripts/seed_akademik.py: 26 + tingkat + rombel + urut."""
    return f"26{kelas[0]}{ROMBEL_DIGIT[kelas]}{nomor:02d}"


def school_days(start: date, end: date) -> list[date]:
    days, cursor = [], start
    while cursor <= end:
        if cursor.weekday() < 5:
            days.append(cursor)
        cursor += timedelta(days=1)
    return days


def rng_for(*parts: object) -> random.Random:
    """Random dengan seed tetap per entitas: hasil sama pada setiap run, urutan tidak berpengaruh."""
    return random.Random(":".join([str(RANDOM_SEED), *(str(p) for p in parts)]))


def dummy_parent(nis: str) -> tuple[str, str]:
    rng = rng_for("ortu", nis)
    family = rng.choice(FAMILY_NAMES)
    if rng.random() < 0.5:
        nama = f"Bapak {rng.choice(FATHER_NAMES)} {family}"
    else:
        nama = f"Ibu {rng.choice(MOTHER_NAMES)} {family}"
    no_hp = rng.choice(HP_PREFIX) + "".join(rng.choice("0123456789") for _ in range(7))
    return nama, no_hp


def load_workbook_json(workbook: Path, reader_python: str | None) -> dict:
    """Jalankan scripts/read_rekap_workbook.py (validasi ketat) dan ambil JSON-nya."""
    reader = Path(__file__).with_name("read_rekap_workbook.py")
    if not reader.is_file():
        raise SystemExit(f"Pembaca workbook tidak ditemukan: {reader}")

    candidates = [reader_python] if reader_python else [sys.executable, "python3", "python"]
    chosen: str | None = None
    for candidate in candidates:
        if not candidate:
            continue
        try:
            probe = subprocess.run(
                [candidate, "-c", "import openpyxl, sys; sys.stdout.write(openpyxl.__version__)"],
                capture_output=True, text=True, timeout=120,
            )
        except (OSError, subprocess.SubprocessError):
            continue
        if probe.returncode == 0:
            chosen, version = candidate, probe.stdout.strip()
            break
    if chosen is None:
        raise SystemExit(
            "Tidak ada interpreter Python dengan openpyxl. Pasang openpyxl, atau tunjuk "
            "interpreter lewat --reader-python /path/to/python."
        )

    result = subprocess.run(
        [chosen, str(reader), str(workbook)], capture_output=True, text=True, timeout=600,
    )
    if result.returncode != 0:
        raise SystemExit(
            f"Pembaca workbook gagal (kode {result.returncode}):\n"
            f"{result.stderr.strip() or result.stdout.strip()}"
        )
    data = json.loads(result.stdout)
    print(f"  pembaca: {Path(chosen).name} (openpyxl {version})")
    return data


def count_table(db: Session, table: str) -> int:
    return int(db.scalar(text(f'select count(*) from "{table}"')) or 0)


def face_recognition_rows(db: Session) -> int:
    """Dihitung lewat SQL mentah: skrip ini tidak pernah memetakan/menyentuh model Face Recognition."""
    return count_table(db, "wajah_siswa")


# --------------------------------------------------------------------------- fase-fase impor


def ensure_periods(db: Session, report: Report) -> dict[tuple[str, int], PeriodeAkademik]:
    periods: dict[tuple[str, int], PeriodeAkademik] = {}
    for key, (mulai, selesai) in PERIOD_DATES.items():
        tahun_ajaran, semester = key
        periode = db.scalar(
            select(PeriodeAkademik).where(
                PeriodeAkademik.tahun_ajaran == tahun_ajaran,
                PeriodeAkademik.semester == semester,
            )
        )
        if periode is None:
            periode = PeriodeAkademik(
                tahun_ajaran=tahun_ajaran,
                semester=semester,
                tanggal_mulai=mulai,
                tanggal_selesai=selesai,
                aktif=False,
            )
            db.add(periode)
            db.flush()
            report.bump("periode_akademik: dibuat")
        else:
            if (periode.tanggal_mulai, periode.tanggal_selesai) != (mulai, selesai):
                report.note(
                    f"Periode {tahun_ajaran} S{semester} sudah ada dengan rentang "
                    f"{periode.tanggal_mulai}..{periode.tanggal_selesai}; rentang lama dipertahankan."
                )
            report.bump("periode_akademik: sudah ada")
        periods[key] = periode

    # Maksimal satu periode aktif (unique index parsial): matikan semua dulu, baru nyalakan satu.
    for periode in periods.values():
        if periode.aktif:
            periode.aktif = False
            report.bump("periode_akademik: aktif dilepas")
    db.flush()
    active = periods[ACTIVE_PERIOD]
    if not active.aktif:
        active.aktif = True
        report.bump("periode_akademik: aktif diset")

    pengaturan = db.get(PengaturanSekolah, True)
    if pengaturan is not None and pengaturan.tahun_ajaran != ACTIVE_PERIOD[0]:
        report.note(
            f"pengaturan_sekolah.tahun_ajaran {pengaturan.tahun_ajaran!r} -> "
            f"{ACTIVE_PERIOD[0]!r} (menyesuaikan periode aktif)."
        )
        pengaturan.tahun_ajaran = ACTIVE_PERIOD[0]
        report.bump("pengaturan_sekolah: diperbarui")
    return periods


def ensure_classes(db: Session, report: Report) -> dict[str, Kelas]:
    classes: dict[str, Kelas] = {}
    for name in CLASSES:
        kelas = db.scalar(select(Kelas).where(Kelas.nama_kelas == name))
        if kelas is None:
            kelas = Kelas(nama_kelas=name)
            db.add(kelas)
            db.flush()
            report.bump("kelas: dibuat")
        else:
            report.bump("kelas: sudah ada")
        classes[name] = kelas
    return classes


def ensure_teachers(db: Session, report: Report) -> dict[str, Guru]:
    teachers: dict[str, Guru] = {}
    for key, nama, nip, kelas_wali, jabatan in TEACHERS:
        email = f"{key}@{DOMAIN}"
        user = find_user_by_email(db, email)
        if user is None:
            user = create_user(
                db,
                role=UserRole.GURU,
                email=email,
                nama=nama,
                password=DEMO_PASSWORD,
                must_change_password=False,
                nip=nip,
                commit=False,
            )
            report.bump("users(guru): dibuat")
        elif user.role is not UserRole.GURU or user.guru_profile is None:
            raise ConflictError(
                f"Email {email} sudah dipakai dengan role {user.role}; tidak bisa jadi akun guru."
            )
        guru = user.guru_profile
        if guru.nip and guru.nip != nip:
            report.note(f"NIP guru {guru.nama} ({guru.nip}) dipertahankan, tidak ditimpa.")
        elif not guru.nip:
            guru.nip = nip
            report.bump("guru: NIP dilengkapi")
        if not guru.jabatan:
            guru.jabatan = jabatan
        if not guru.tampil_publik:
            guru.tampil_publik = True
        teachers[key] = guru
        report.bump("guru: siap")

    # Wali kelas: hanya diisi bila kelas itu belum punya wali (jangan merebut wali yang ada).
    for key, _nama, _nip, kelas_wali, _jabatan in TEACHERS:
        if not kelas_wali:
            continue
        kelas = db.scalar(select(Kelas).where(Kelas.nama_kelas == kelas_wali))
        guru = teachers[key]
        if kelas is None:
            raise ConflictError(f"Kelas {kelas_wali} tidak ditemukan saat menetapkan wali.")
        if kelas.wali_kelas_id is None:
            kelas.wali_kelas_id = guru.id
            report.bump("kelas: wali ditetapkan")
        elif kelas.wali_kelas_id != guru.id:
            report.note(
                f"Kelas {kelas_wali} sudah punya wali (guru id {kelas.wali_kelas_id}); "
                f"tidak ditimpa. {guru.nama} tetap mengajar mapel di kelas itu."
            )
    db.flush()
    return teachers


def ensure_teaching_assignments(
    db: Session, teachers: dict[str, Guru], classes: dict[str, Kelas],
    subjects: dict[str, MataPelajaran], report: Report,
) -> dict[tuple[int, int], int]:
    """mapel_guru per (kelas, mapel) -> guru_id pencatat nilai."""
    wanted: list[tuple[str, str, str]] = []
    for kelas_name in CLASSES:
        for key, _nama, _nip, kelas_wali, _jabatan in TEACHERS:
            if kelas_wali == kelas_name:
                wanted.extend((key, kelas_name, kode) for kode in WALI_SUBJECTS)
        wanted.append((LANGUAGE_TEACHER_KEY, kelas_name, LANGUAGE_SUBJECT))

    recorder: dict[tuple[int, int], int] = {}
    for key, kelas_name, kode in wanted:
        guru, kelas, mapel = teachers[key], classes[kelas_name], subjects[kode]
        exists = db.scalar(
            select(MapelGuru).where(
                MapelGuru.guru_id == guru.id,
                MapelGuru.kelas_id == kelas.id,
                MapelGuru.mapel_id == mapel.id,
            )
        )
        if exists is None:
            db.add(MapelGuru(guru_id=guru.id, kelas_id=kelas.id, mapel_id=mapel.id))
            report.bump("mapel_guru: dibuat")
        else:
            report.bump("mapel_guru: sudah ada")
        recorder[(kelas.id, mapel.id)] = guru.id
    db.flush()
    return recorder


def ensure_subjects(db: Session, report: Report) -> dict[str, MataPelajaran]:
    subjects: dict[str, MataPelajaran] = {}
    for kode in SUBJECT_TO_KODE.values():
        mapel = db.scalar(select(MataPelajaran).where(MataPelajaran.kode == kode))
        if mapel is None:
            raise ConflictError(
                f"Mata pelajaran {kode} tidak ada di database. Skrip ini memetakan ke skema yang "
                "sudah ada dan tidak membuat mapel baru."
            )
        if not mapel.aktif:
            # Baris template ini nonaktif sejak schema.sql dengan deskripsi
            # "mata pelajaran pilihan. Aktifkan bila diterapkan sekolah." Workbook membuktikan
            # sekolah menerapkannya (336 nilai asli), dan selama nonaktif aplikasi menyembunyikan
            # mapel ini dari daftar mapel guru sehingga nilainya tidak bisa didemokan.
            mapel.aktif = True
            report.bump("mata_pelajaran: diaktifkan")
            report.note(f"{kode} ({mapel.nama}) diaktifkan: sudah nonaktif sejak template awal.")
        else:
            report.bump("mata_pelajaran: sudah aktif")
        subjects[kode] = mapel
    report.note(
        "Mapel Excel dipetakan ke mata_pelajaran yang sudah ada: "
        + ", ".join(f"{s} -> {m.kode} (id {m.id})" for s, m in
                    zip(SUBJECT_TO_KODE, (subjects[k] for k in SUBJECT_TO_KODE.values())))
    )
    return subjects


def ensure_students(
    db: Session, data: dict, classes: dict[str, Kelas], report: Report,
) -> dict[str, Siswa]:
    """Orang tua + siswa. Nama/NIS/kelas dari Excel tidak pernah ditimpa bila sudah ada."""
    existing_by_nis = {
        nis: siswa for nis, siswa in db.execute(
            select(Siswa.nis, Siswa).where(Siswa.nis.is_not(None))
        ).all()
    }
    students: dict[str, Siswa] = {}

    for row in data["students"]:
        kelas = classes[row["kelas"]]
        nis = nis_for(row["kelas"], row["no"])
        nama = row["nama"]

        # --- orang tua (siswa.orang_tua_id NOT NULL, orang_tua.user_id NOT NULL UNIQUE)
        email = f"ortu.{nis}@{DOMAIN}"
        parent_name, parent_phone = dummy_parent(nis)
        user = find_user_by_email(db, email)
        if user is None:
            user = create_user(
                db,
                role=UserRole.ORTU,
                email=email,
                nama=parent_name,
                password=DEMO_PASSWORD,
                must_change_password=False,
                no_hp=parent_phone,
                commit=False,
            )
            report.bump("users(ortu): dibuat")
            report.bump("orang_tua: dibuat")
        elif user.role is not UserRole.ORTU or user.ortu_profile is None:
            report.conflict(f"Akun {email} sudah ada dengan role {user.role}; orang tua dilewati.")
            continue
        parent: OrangTua = user.ortu_profile

        # --- siswa
        siswa = existing_by_nis.get(nis)
        if siswa is None:
            siswa = db.scalar(
                select(Siswa).where(Siswa.nama == nama, Siswa.kelas_id == kelas.id)
            )
        if siswa is None:
            siswa = Siswa(nis=nis, nama=nama, kelas_id=kelas.id, orang_tua_id=parent.id)
            db.add(siswa)
            db.flush()
            existing_by_nis[nis] = siswa
            report.bump("siswa: dibuat")
        else:
            if siswa.nama != nama:
                report.conflict(
                    f"NIS {nis}: nama di database {siswa.nama!r} != workbook {nama!r}. "
                    "Data lama tidak ditimpa; selesaikan dulu sebelum impor ulang."
                )
                continue
            if siswa.kelas_id != kelas.id:
                report.conflict(
                    f"{nama!r} (NIS {siswa.nis}) ada di kelas id {siswa.kelas_id}, workbook "
                    f"menyatakan {row['kelas']} (id {kelas.id}). Kelas tidak dipindahkan otomatis."
                )
                continue
            if siswa.nis != nis:
                report.note(
                    f"{nama!r} sudah punya NIS {siswa.nis}; NIS lama dipertahankan "
                    f"(pola {nis} tidak dipakai)."
                )
            if siswa.orang_tua_id != parent.id:
                report.note(
                    f"{nama!r} sudah terhubung ke orang_tua id {siswa.orang_tua_id}; tidak diubah."
                )
            report.bump("siswa: sudah ada")
        students[nis] = siswa
    db.flush()
    return students


def ensure_components(
    db: Session, periods: dict[tuple[str, int], PeriodeAkademik],
    subjects: dict[str, MataPelajaran], report: Report,
) -> dict[tuple[tuple[str, int], str], KomponenPenilaian]:
    """Satu komponen per (periode, mapel) dengan bobot NULL.

    Satu komponen membuat nilai rapor tahunan tampil apa adanya: ``final_score`` tanpa bobot
    adalah rata-rata nilai komponen, dan hanya ada satu nilai per komponen, sehingga hasil
    akhirnya persis nilai workbook (setelah q2). ``subject_result`` pun berstatus LENGKAP.
    """
    components: dict[tuple[tuple[str, int], str], KomponenPenilaian] = {}
    for level, key in LEVEL_TO_PERIOD.items():
        periode = periods[key]
        for kode, mapel in subjects.items():
            nama = f"Rekap Tahunan Kelas {level}"
            found = db.scalar(
                select(KomponenPenilaian).where(
                    KomponenPenilaian.periode_id == periode.id,
                    KomponenPenilaian.mapel_id == mapel.id,
                    func.lower(KomponenPenilaian.nama) == nama.lower(),
                )
            )
            if found is not None:
                components[(key, kode)] = found
                report.bump("komponen_penilaian: sudah ada")
                continue
            komponen = KomponenPenilaian(
                periode_id=periode.id,
                mapel_id=mapel.id,
                kategori=KATEGORI_MAP[kode],
                nama=nama,
                deskripsi=(
                    f"Nilai rapor tahunan Kelas {level} dari workbook "
                    f"Rekap_Nilai_6A_6B_6C.xlsx (kolom {dict((v, k) for k, v in SUBJECT_TO_KODE.items())[kode]}). "
                    "Satu komponen per tingkat agar nilai sumber tampil apa adanya (tanpa bobot)."
                ),
                bobot=None,
                aktif=True,
                urutan=mapel.urutan,
            )
            db.add(komponen)
            db.flush()
            components[(key, kode)] = komponen
            report.bump("komponen_penilaian: dibuat")
    return components


def import_grades(
    db: Session, data: dict, students: dict[str, Siswa],
    components: dict[tuple[tuple[str, int], str], KomponenPenilaian],
    periods: dict[tuple[str, int], PeriodeAkademik],
    subjects: dict[str, MataPelajaran],
    recorder: dict[tuple[int, int], int],
    today: date, report: Report,
) -> None:
    """Tulis 1008 nilai. Kunci alami: (siswa_id, komponen_id)."""
    component_ids = [c.id for c in components.values()]
    existing = {
        (siswa_id, komponen_id): nilai
        for siswa_id, komponen_id, nilai in db.execute(
            select(Nilai.siswa_id, Nilai.komponen_id, Nilai).where(
                Nilai.komponen_id.in_(component_ids)
            )
        ).all()
    }

    for row in data["students"]:
        nis = nis_for(row["kelas"], row["no"])
        siswa = students.get(nis)
        if siswa is None:  # sudah dicatat sebagai konflik
            report.bump("nilai: dilewati (siswa konflik)", 12)
            continue
        for subject, kode in SUBJECT_TO_KODE.items():
            mapel_id = subjects[kode].id
            for level in LEVELS:
                key = LEVEL_TO_PERIOD[level]
                periode = periods[key]
                komponen = components[(key, kode)]
                source = Decimal(row["values"][f"{subject}|{level}"])
                stored = q2(source)
                if stored != source:
                    report.rounding.append(
                        (row["kelas"], row["nama"], f"{subject} Kelas {level}",
                         str(source), str(stored))
                    )
                # Tanggal = tanggal rapor: akhir periode, tidak pernah melewati hari ini
                # (trigger nilai_sinkron_periode menolak tanggal di luar rentang periode).
                tanggal = min(periode.tanggal_selesai, today)
                dicatat_oleh = recorder.get((siswa.kelas_id, mapel_id))
                current = existing.get((siswa.id, komponen.id))
                if current is None:
                    db.add(
                        Nilai(
                            siswa_id=siswa.id,
                            komponen_id=komponen.id,
                            periode_id=periode.id,
                            mapel_id=mapel_id,
                            kategori=komponen.kategori,
                            jenis_ujian=komponen.nama,
                            nilai=stored,
                            tanggal=tanggal,
                            catatan_guru=None,
                            dicatat_oleh=dicatat_oleh,
                        )
                    )
                    report.bump("nilai: dibuat")
                elif q2(Decimal(str(current.nilai))) != stored:
                    report.note(
                        f"Nilai {row['nama']} {subject} Kelas {level} di database "
                        f"{current.nilai} != workbook {stored}; dikembalikan ke nilai workbook."
                    )
                    current.nilai = stored
                    current.tanggal = tanggal
                    report.bump("nilai: diperbarui")
                else:
                    report.bump("nilai: sudah sesuai")
    db.flush()


def ensure_rules(
    db: Session, periods: dict[tuple[str, int], PeriodeAkademik], report: Report,
) -> None:
    admin_id = db.scalar(select(User.id).where(User.role == UserRole.ADMIN).order_by(User.id).limit(1))
    metode, batas_mahir, batas_cukup = DEMO_RULE
    for periode in periods.values():
        if db.get(AturanKlasifikasi, periode.id) is not None:
            report.bump("aturan_klasifikasi: sudah ada")
            continue
        db.add(
            AturanKlasifikasi(
                periode_id=periode.id,
                metode=metode,
                batas_mahir=batas_mahir,
                batas_cukup=batas_cukup,
                diubah_oleh=admin_id,
            )
        )
        report.bump("aturan_klasifikasi: dibuat")
    db.flush()


def seed_attendance(
    db: Session, students: dict[str, Siswa], classes: dict[str, Kelas],
    periods: dict[tuple[str, int], PeriodeAkademik], today: date, report: Report,
) -> None:
    """Absensi DUMMY untuk 84 siswa (seed tetap). Selalu metode_input='manual'."""
    our_ids = [s.id for s in students.values()]
    already = {
        (siswa_id, tanggal)
        for siswa_id, tanggal in db.execute(
            select(Absensi.siswa_id, Absensi.tanggal).where(Absensi.siswa_id.in_(our_ids))
        ).all()
    }
    rows: list[dict] = []
    for kelas_name in CLASSES:
        kelas = classes[kelas_name]
        wali_id = kelas.wali_kelas_id
        for siswa in (s for s in students.values() if s.kelas_id == kelas.id):
            rng = rng_for("absensi", siswa.nis or siswa.id)
            for key, periode in periods.items():
                limit = ATTENDANCE_DAYS_ACTIVE if key == ACTIVE_PERIOD else ATTENDANCE_DAYS_PAST
                # Periode lampau dibatasi tanggal_selesai-nya sendiri; periode aktif diisi
                # sampai HARI INI. Tanpa hari ini, kartu kelas menampilkan "0% hadir" padahal
                # tren kehadiran di layar yang sama ~96% — statistik jadi saling bertentangan.
                end = min(periode.tanggal_selesai, today)
                if periode.tanggal_mulai > end:
                    continue
                days = school_days(periode.tanggal_mulai, end)[-limit:]
                for day in days:
                    roll = rng.random()
                    if roll < 0.90:
                        status, waktu = StatusAbsensi.HADIR, time(6, rng.randint(40, 59))
                    elif roll < 0.945:
                        status, waktu = StatusAbsensi.TERLAMBAT, time(7, rng.randint(16, 40))
                    elif roll < 0.965:
                        status, waktu = StatusAbsensi.IZIN, None
                    elif roll < 0.985:
                        status, waktu = StatusAbsensi.SAKIT, None
                    else:
                        status, waktu = StatusAbsensi.ALPA, None
                    if (siswa.id, day) in already:
                        continue
                    already.add((siswa.id, day))
                    rows.append(
                        {
                            "siswa_id": siswa.id,
                            "tanggal": day,
                            "waktu": waktu,
                            "status": status,
                            "metode_input": MetodeInput.MANUAL,
                            "catatan": ATTENDANCE_NOTES.get(status),
                            "dicatat_oleh": wali_id,
                        }
                    )
    if rows:
        db.execute(
            pg_insert(Absensi)
            .values(rows)
            .on_conflict_do_nothing(index_elements=["siswa_id", "tanggal"])
        )
        report.bump("absensi: diajukan", len(rows))
    db.flush()


def recompute_all(
    db: Session, periods: dict[tuple[str, int], PeriodeAkademik], report: Report,
) -> None:
    for key, periode in sorted(periods.items(), key=lambda kv: kv[1].tanggal_mulai):
        dihitung, mahir = grading_service.recompute(db, periode)
        report.bump("klasifikasi_siswa: dihitung", dihitung)
        report.note(f"Recompute {periode.tahun_ajaran} S{key[1]}: {dihitung} siswa, {mahir} berubah.")
    db.flush()


# --------------------------------------------------------------------------- verifikasi


def verify(
    db: Session, data: dict, periods: dict[tuple[str, int], PeriodeAkademik],
    components: dict[tuple[tuple[str, int], str], KomponenPenilaian], report: Report,
) -> list[tuple[str, bool, str]]:
    checks: list[tuple[str, bool, str]] = []

    def add(name: str, ok: bool, detail: str) -> None:
        checks.append((name, ok, detail))

    per_class = dict(
        db.execute(
            select(Kelas.nama_kelas, func.count(Siswa.id))
            .join(Siswa, Siswa.kelas_id == Kelas.id)
            .where(Kelas.nama_kelas.in_(CLASSES))
            .group_by(Kelas.nama_kelas)
        ).all()
    )
    detail = ", ".join(f"{c}={per_class.get(c, 0)}" for c in CLASSES)
    add("Distribusi siswa 28/28/28", all(per_class.get(c) == 28 for c in CLASSES), detail)

    workbook_names = {row["nama"] for row in data["students"]}
    db_names = {
        nama for (nama,) in db.execute(
            select(Siswa.nama).join(Kelas, Kelas.id == Siswa.kelas_id).where(
                Kelas.nama_kelas.in_(CLASSES)
            )
        ).all()
    }
    add("Nama siswa = workbook (84)", db_names == workbook_names,
        f"db={len(db_names)} workbook={len(workbook_names)} "
        f"selisih={sorted(db_names ^ workbook_names)[:5]}")

    dupes = db.execute(
        select(Siswa.nama, func.count()).group_by(Siswa.nama).having(func.count() > 1)
    ).all()
    add("Tidak ada nama siswa duplikat", not dupes, f"{len(dupes)} duplikat")

    # --- perbandingan SELURUH 1008 nilai (bukan sampel)
    component_ids = [c.id for c in components.values()]
    stored = {
        (siswa_id, komponen_id): Decimal(str(nilai))
        for siswa_id, komponen_id, nilai in db.execute(
            select(Nilai.siswa_id, Nilai.komponen_id, Nilai.nilai).where(
                Nilai.komponen_id.in_(component_ids)
            )
        ).all()
    }
    add("Jumlah nilai rekap = 1008", len(stored) == 1008, f"tersimpan={len(stored)}")

    id_by_nis = {
        nis: int(sid) for nis, sid in db.execute(
            select(Siswa.nis, Siswa.id).where(Siswa.nis.in_(
                [nis_for(r["kelas"], r["no"]) for r in data["students"]]
            ))
        ).all()
    }
    mismatches: list[str] = []
    compared = 0
    for row in data["students"]:
        siswa_id = id_by_nis.get(nis_for(row["kelas"], row["no"]))
        if siswa_id is None:
            mismatches.append(f"{row['nama']}: siswa tidak ditemukan")
            continue
        for subject, kode in SUBJECT_TO_KODE.items():
            for level in LEVELS:
                komponen = components[(LEVEL_TO_PERIOD[level], kode)]
                expected = q2(Decimal(row["values"][f"{subject}|{level}"]))
                got = stored.get((siswa_id, komponen.id))
                compared += 1
                if got is None:
                    mismatches.append(f"{row['nama']} {subject} K{level}: hilang")
                elif got != expected:
                    mismatches.append(f"{row['nama']} {subject} K{level}: db={got} excel={expected}")
    add("Semua sel dibandingkan", compared == 1008, f"dibandingkan={compared}/1008")
    add("Nilai DB = workbook (semua sel)", not mismatches,
        f"{len(mismatches)} beda" + (f"; contoh: {mismatches[:3]}" if mismatches else ""))

    # --- presisi sumber: hitung nilai yang secara matematis tidak muat di numeric(5,2)
    three_decimal = sum(
        1
        for row in data["students"]
        for v in row["values"].values()
        if -Decimal(v).as_tuple().exponent > 2
    )
    add("Nilai berpresisi >2 desimal", three_decimal == len(report.rounding),
        f"workbook={three_decimal} dicatat={len(report.rounding)} (dibulatkan q2 ke numeric(5,2))")

    orphans = db.scalar(text("""
        select count(*) from nilai n
        left join siswa s on s.id = n.siswa_id
        left join kelas k on k.id = s.kelas_id
        left join komponen_penilaian kp on kp.id = n.komponen_id
        left join periode_akademik p on p.id = n.periode_id
        left join mata_pelajaran m on m.id = n.mapel_id
        where n.komponen_id is not null
          and (s.id is null or k.id is null or kp.id is null or p.id is null or m.id is null)
    """))
    add("FK nilai -> siswa/kelas/komponen/periode/mapel", orphans == 0, f"yatim={orphans}")

    orphan_siswa = db.scalar(text("""
        select count(*) from siswa s
        left join kelas k on k.id = s.kelas_id
        left join orang_tua o on o.id = s.orang_tua_id
        left join users u on u.id = o.user_id
        where k.id is null or o.id is null or u.id is null
    """))
    add("FK siswa -> kelas/orang_tua/akun", orphan_siswa == 0, f"yatim={orphan_siswa}")

    orphan_teach = db.scalar(text("""
        select count(*) from mapel_guru mg
        left join guru g on g.id = mg.guru_id
        left join kelas k on k.id = mg.kelas_id
        left join mata_pelajaran m on m.id = mg.mapel_id
        where g.id is null or k.id is null or (mg.mapel_id is not null and m.id is null)
    """))
    add("FK mapel_guru -> guru/kelas/mapel", orphan_teach == 0, f"yatim={orphan_teach}")

    wali_ok = db.scalar(
        text(
            "select count(*) from kelas where wali_kelas_id is null and nama_kelas in :names"
        ).bindparams(bindparam("names", expanding=True)),
        {"names": list(CLASSES)},
    )
    add("Setiap kelas 6 punya wali", wali_ok == 0, f"tanpa wali={wali_ok}")

    mapel_nonaktif = db.scalar(
        text(
            "select count(*) from mata_pelajaran where not aktif and kode in :kodes"
        ).bindparams(bindparam("kodes", expanding=True)),
        {"kodes": list(SUBJECT_TO_KODE.values())},
    )
    add("3 mapel Excel aktif (tampil di aplikasi)", mapel_nonaktif == 0,
        f"nonaktif={mapel_nonaktif}")

    orphan_klas = db.scalar(text("""
        select count(*) from klasifikasi_siswa ks
        left join siswa s on s.id = ks.siswa_id
        left join periode_akademik p on p.id = ks.periode_id
        where s.id is null or p.id is null
    """))
    add("FK klasifikasi_siswa", orphan_klas == 0, f"yatim={orphan_klas}")

    period_span = db.execute(text("""
        select count(*) filter (where tanggal < tanggal_mulai or tanggal > tanggal_selesai) bad,
               count(*) total
        from nilai n join periode_akademik p on p.id = n.periode_id
    """)).one()
    add("Tanggal nilai di dalam rentang periode", period_span.bad == 0,
        f"di luar rentang={period_span.bad} dari {period_span.total}")

    one_active = db.scalar(text("select count(*) from periode_akademik where aktif"))
    add("Tepat satu periode aktif", one_active == 1, f"aktif={one_active}")

    fr = face_recognition_rows(db)
    add("Face Recognition tetap kosong", fr == 0, f"wajah_siswa={fr} baris")
    fr_input = db.scalar(text(
        "select count(*) from absensi where metode_input = 'face_recognition'"
    ))
    add("Tidak ada absensi face_recognition", fr_input == 0, f"baris={fr_input}")

    return checks


# --------------------------------------------------------------------------- laporan lokal


def write_local_reports(report_dir: Path, report: Report, checks, data: dict, applied: bool) -> list[Path]:
    report_dir.mkdir(parents=True, exist_ok=True)
    written: list[Path] = []

    if report.rounding:
        path = report_dir / "import_pembulatan_nilai.csv"
        with path.open("w", newline="", encoding="utf-8") as handle:
            writer = csv.writer(handle)
            writer.writerow(["kelas", "nama", "mapel_tingkat", "nilai_eksak_workbook", "nilai_tersimpan"])
            writer.writerows(report.rounding)
        written.append(path)

    accounts = report_dir / "demo_accounts.txt"
    lines = [
        "Kredensial demo EduSense (database sdn02) - file LOKAL, jangan di-commit/dipublikasikan.",
        f"Dihasilkan: {date.today().isoformat()} | mode: {'APPLY' if applied else 'DRY-RUN'}",
        f"Password demo semua akun di bawah: {DEMO_PASSWORD}",
        "",
        "Admin:",
        "  admin@sdn02.test",
        "",
        "Guru (wali kelas 6 + guru Bahasa Inggris, dibuat oleh impor ini):",
    ]
    lines += [f"  {key}@{DOMAIN}  -  {nama}" for key, nama, _n, _w, _j in TEACHERS]
    lines += [
        "",
        "Guru yang sudah ada sebelumnya:",
        "  rina@sdn02.test   - Bu Rina Wulandari (Wali Kelas 5A)",
        "  andi@sdn02.test   - Pak Andi Pratama",
        "  sari@sdn02.test   - Bu Sari Dewi (Wali Kelas 5B)",
        "  hadi@sdn02.test   - Pak Hadi Nugroho (wajib ganti password saat login pertama)",
        "",
        "Orang tua (84 akun, satu per siswa 6A/6B/6C):",
        "  pola email: ortu.<NIS>@sdn02.test",
        "  NIS siswa : 2661<01..28> = 6A, 2662<01..28> = 6B, 2663<01..28> = 6C",
        "  contoh    : ortu.266101@sdn02.test (siswa 6A nomor 1)",
        "",
        "Catatan: password database PostgreSQL TIDAK dicatat di sini dan tidak pernah dicetak.",
    ]
    accounts.write_text("\n".join(lines) + "\n", encoding="utf-8")
    written.append(accounts)

    summary = report_dir / "import_summary.json"
    summary.write_text(
        json.dumps(
            {
                "tanggal": date.today().isoformat(),
                "mode": "apply" if applied else "dry-run",
                "workbook": data["workbook"],
                "totals_workbook": data["totals"],
                **report.as_dict(),
                "verifikasi": [
                    {"check": name, "ok": bool(ok), "detail": detail} for name, ok, detail in checks
                ],
            },
            ensure_ascii=False,
            indent=1,
        ),
        encoding="utf-8",
    )
    written.append(summary)
    return written


# --------------------------------------------------------------------------- orkestrasi


def run_import(
    db: Session, data: dict, today: date, *, apply: bool, with_dummy: bool,
    with_attendance: bool, report: Report,
) -> list[tuple[str, bool, str]]:
    before = face_recognition_rows(db)
    if before != 0:
        raise ConflictError(
            f"wajah_siswa berisi {before} baris. Face Recognition harus tetap kosong dan skrip ini "
            "tidak boleh mengubahnya; periksa dulu sebelum melanjutkan."
        )

    print("\n[1/9] Periode akademik")
    periods = ensure_periods(db, report)
    for key, periode in sorted(periods.items(), key=lambda kv: kv[1].tanggal_mulai):
        print(f"      {periode.tahun_ajaran} S{key[1]}  {periode.tanggal_mulai}..{periode.tanggal_selesai}"
              f"{'  [AKTIF]' if periode.aktif else ''}")

    print("[2/9] Mata pelajaran (harus sudah ada)")
    subjects = ensure_subjects(db, report)
    for subject, kode in SUBJECT_TO_KODE.items():
        print(f"      {subject:<18} -> {kode} (id {subjects[kode].id}, aktif={subjects[kode].aktif})")

    print("[3/9] Kelas 6A/6B/6C")
    classes = ensure_classes(db, report)

    teachers: dict[str, Guru] = {}
    recorder: dict[tuple[int, int], int] = {}
    if with_dummy:
        print("[4/9] Guru dummy + wali kelas + penugasan mapel")
        teachers = ensure_teachers(db, report)
        recorder = ensure_teaching_assignments(db, teachers, classes, subjects, report)
        for (kelas_id, mapel_id), guru_id in sorted(recorder.items()):
            print(f"      kelas {kelas_id} x mapel {mapel_id} -> guru {guru_id}")
    else:
        print("[4/9] Guru dummy dilewati (--skip-dummy)")
        for kelas_name in CLASSES:
            kelas = classes[kelas_name]
            for kode in (*WALI_SUBJECTS, LANGUAGE_SUBJECT):
                if kelas.wali_kelas_id:
                    recorder[(kelas.id, subjects[kode].id)] = kelas.wali_kelas_id

    print("[5/9] Orang tua + 84 siswa dari workbook")
    students = ensure_students(db, data, classes, report)
    print(f"      siswa siap: {len(students)}/84")

    print("[6/9] Komponen penilaian (1 per periode x mapel, tanpa bobot)")
    components = ensure_components(db, periods, subjects, report)

    print("[7/9] Nilai rekap (84 siswa x 3 mapel x 4 tingkat = 1008)")
    import_grades(db, data, students, components, periods, subjects, recorder, today, report)

    print("[8/9] Aturan klasifikasi" + ("" if with_dummy else " (dilewati)"))
    if with_dummy:
        ensure_rules(db, periods, report)

    if with_dummy and with_attendance:
        print("[9/9] Absensi dummy + recompute klasifikasi")
        seed_attendance(db, students, classes, periods, today, report)
    else:
        print("[9/9] Absensi dummy dilewati")
    if with_dummy:
        recompute_all(db, periods, report)

    checks = verify(db, data, periods, components, report)
    after = face_recognition_rows(db)
    checks.append(("wajah_siswa tidak berubah", after == before == 0, f"sebelum={before} sesudah={after}"))
    return checks


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--workbook", type=Path, default=DEFAULT_WORKBOOK)
    parser.add_argument("--reader-python", default=None,
                        help="Interpreter Python yang punya openpyxl (default: dicari otomatis)")
    parser.add_argument("--apply", action="store_true", help="Tulis ke database (default: dry-run)")
    parser.add_argument("--yes", action="store_true", help="Konfirmasi non-interaktif untuk --apply")
    parser.add_argument("--skip-dummy", action="store_true",
                        help="Hanya impor data Excel; lewati guru/aturan/absensi dummy")
    parser.add_argument("--skip-attendance", action="store_true", help="Lewati pembuatan absensi dummy")
    parser.add_argument("--report-dir", type=Path, default=DEFAULT_REPORT_DIR,
                        help=f"Folder laporan lokal di luar repo (default: {DEFAULT_REPORT_DIR})")
    parser.add_argument("--today", type=date.fromisoformat, default=None,
                        help="Anggap hari ini tanggal tertentu (YYYY-MM-DD); untuk uji reproduktif")
    args = parser.parse_args(argv)

    settings = get_settings()
    if args.apply and settings.is_production:
        raise SystemExit("Ditolak: impor demo tidak boleh berjalan pada ENVIRONMENT=production.")
    if args.apply and not args.yes:
        raise SystemExit("--apply membutuhkan --yes (atau jalankan tanpa --apply untuk dry-run).")

    today = args.today or date.today()
    print(f"Workbook : {args.workbook}")
    print(f"Tanggal  : {today.isoformat()}")
    print(f"Mode     : {'APPLY (menulis)' if args.apply else 'DRY-RUN (tidak menulis)'}")

    print("\n[0/9] Membaca + memvalidasi workbook")
    data = load_workbook_json(args.workbook, args.reader_python)
    totals = data["totals"]
    print(f"      sheet={data['sheets']}")
    print(f"      siswa={totals['students']} per_kelas={totals['per_sheet']} nilai={totals['values']}")
    if totals["students"] != 84 or totals["values"] != 1008:
        raise SystemExit("Jumlah siswa/nilai tidak sesuai harapan (84/1008); impor dibatalkan.")
    if totals["names_with_stray_whitespace"]:
        print(f"      peringatan: nama dengan spasi liar: {totals['names_with_stray_whitespace']}")

    report = Report()
    engine = build_engine(settings.database_url)
    session_factory = build_session_factory(engine)
    db = session_factory()
    baseline = {t: count_table(db, t) for t in (
        "periode_akademik", "kelas", "siswa", "orang_tua", "users", "guru", "mapel_guru",
        "komponen_penilaian", "nilai", "absensi", "aturan_klasifikasi", "klasifikasi_siswa",
        "wajah_siswa",
    )}
    print("\nJumlah record awal:", json.dumps(baseline, ensure_ascii=False))

    try:
        checks = run_import(
            db, data, today,
            apply=args.apply,
            with_dummy=not args.skip_dummy,
            with_attendance=not args.skip_attendance,
            report=report,
        )
        if report.conflicts:
            print("\n!! KONFLIK dengan data lama (tidak ada yang ditimpa):")
            for message in report.conflicts:
                print(f"   - {message}")
        if args.apply and not report.conflicts:
            db.commit()
            print("\nCOMMIT berhasil (satu transaksi).")
        elif args.apply:
            db.rollback()
            print("\nROLLBACK: ada konflik, database tidak diubah.")
        else:
            db.rollback()
            print("\nROLLBACK (dry-run): database tidak diubah.")
    except Exception:
        db.rollback()
        raise
    finally:
        applied = bool(args.apply and not report.conflicts)
        after = {t: count_table(db, t) for t in baseline}

        print("\n=== RINGKASAN ===")
        for key, value in sorted(report.counts.items()):
            print(f"  {key:<34} {value}")
        print("\n=== JUMLAH RECORD (awal -> sesudah) ===")
        for table, start in baseline.items():
            delta = after[table] - start
            arrow = f"+{delta}" if delta > 0 else ("tidak berubah" if delta == 0 else str(delta))
            if not applied:
                arrow = "dry-run"
            print(f"  {table:<22} {start:>7} -> {after[table]:>7}  ({arrow})")

        print("\n=== VERIFIKASI ===")
        failed = 0
        for name, ok, detail in checks:
            print(f"  [{'OK ' if ok else 'GAGAL'}] {name}: {detail}")
            failed += 0 if ok else 1

        if report.rounding:
            print(f"\n  {len(report.rounding)} nilai sumber berpresisi 3 desimal disimpan "
                  "ROUND_HALF_UP ke numeric(5,2) — lihat import_pembulatan_nilai.csv")
        for message in report.notes:
            print(f"  catatan: {message}")

        written = write_local_reports(args.report_dir, report, checks, data, applied)
        print("\n=== LAPORAN LOKAL (di luar repo) ===")
        for path in written:
            print(f"  {path}")

        db.close()
        engine.dispose()

    if report.conflicts:
        return 3
    if applied and failed:
        return 4
    return 0


if __name__ == "__main__":
    sys.exit(main())
