"""Siswa tim pengembang (Alfan, Yanuar, faiq nabil, fahrul) beserta akun orang tuanya.

    python -m scripts.seed_tim                 # TAMBAH siswa tim ke kelas 5A (aman diulang)
    python -m scripts.seed_tim --hapus-demo    # hapus dulu SEMUA siswa demo seeder (minta konfirmasi)

Jalankan SETELAH `python -m scripts.seed` (butuh kelas 5A). Data wajah dimuat dari berkas
db/seed_data/wajah_*.json, yang hanya ada untuk orang yang menyetujui datanya masuk repo (embedding
wajah itu biometrik dan repo ini publik). Siswa tanpa berkas mendaftarkan wajahnya lewat aplikasi.

Password semua akun orang tua di sini sama dengan akun demo (lihat seed.DEMO_PASSWORD).
Hanya untuk development: menolak berjalan bila ENVIRONMENT=production.
"""

import argparse
import json
import sys
from dataclasses import dataclass
from pathlib import Path

from sqlalchemy import delete, func, select, text
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.database import build_engine, build_session_factory
from app.models import Kelas, OrangTua, Siswa, User, WajahSiswa
from app.models.base import UserRole
from app.services.auth_service import create_user
from scripts import seed

KELAS = "5A"
SEED_DIR = Path(__file__).resolve().parent.parent / "db" / "seed_data"


@dataclass(frozen=True)
class TimSpec:
    nama: str
    nis: str | None
    parent_email: str
    parent_nama: str


def _team(domain: str) -> list[TimSpec]:
    return [
        # Alfan memakai akun orang tua demo "wijaya" (Bapak Hendra Wijaya).
        TimSpec("Alfan", "2024001", f"ortu.wijaya@{seed.DOMAIN}", "Bapak Hendra Wijaya"),
        TimSpec("Yanuar", None, f"ortu.yanuar@{domain}", "Orang Tua Yanuar"),
        TimSpec("faiq nabil", None, f"ortu.faiq.nabil@{domain}", "yanto"),
        TimSpec("fahrul", None, f"ortu.fahrul@{domain}", "alex"),
    ]


TEAM_NAMES = ["Alfan", "Yanuar", "faiq nabil", "fahrul"]


def remove_demo_students(db: Session) -> int:
    """Menghapus SEMUA siswa selain siswa tim (siswa demo dari seed dan seed_akademik) dan akun
    orang tua yang tidak punya anak lagi.

    Absensi, nilai, dan data wajah siswa yang dihapus ikut terhapus (ON DELETE CASCADE).
    """
    demo_students = db.scalars(select(Siswa).where(Siswa.nama.notin_(TEAM_NAMES))).all()
    parent_ids = {s.orang_tua_id for s in demo_students}
    for student in demo_students:
        db.delete(student)
    db.flush()

    for parent_id in parent_ids:
        still_has_child = db.scalar(
            select(func.count()).select_from(Siswa).where(Siswa.orang_tua_id == parent_id)
        )
        if still_has_child:
            continue
        parent = db.get(OrangTua, parent_id)
        if parent is not None:
            # Hapus langsung di database (FK ON DELETE CASCADE ke orang_tua), bukan lewat ORM.
            db.execute(delete(User).where(User.id == parent.user_id))
    db.commit()
    return len(demo_students)


def add_team(db: Session, domain: str) -> list[str]:
    """Menambah siswa tim ke kelas 5A. Aman diulang: siswa yang sudah ada dilewati."""
    kelas = db.scalar(select(Kelas).where(Kelas.nama_kelas == KELAS))
    if kelas is None:
        raise RuntimeError(f"Kelas {KELAS} belum ada. Jalankan dulu: python -m scripts.seed")

    added: list[str] = []
    for spec in _team(domain):
        exists = db.scalar(
            select(Siswa.id).where(Siswa.nama == spec.nama, Siswa.kelas_id == kelas.id)
        )
        if exists is not None:
            continue

        user = db.scalar(select(User).where(User.email == spec.parent_email))
        if user is None:
            user = create_user(
                db, role=UserRole.ORTU, email=spec.parent_email, nama=spec.parent_nama,
                password=seed.DEMO_PASSWORD, must_change_password=False, commit=False,
            )
        db.flush()
        parent = db.scalar(select(OrangTua).where(OrangTua.user_id == user.id))

        nis = spec.nis
        if nis is not None and db.scalar(select(Siswa.id).where(Siswa.nis == nis)) is not None:
            nis = None  # NIS sudah dipakai (mis. siswa demo); jalankan --hapus-demo dulu untuk memakainya.
        db.add(Siswa(nis=nis, nama=spec.nama, kelas_id=kelas.id, orang_tua_id=parent.id))
        db.flush()
        added.append(spec.nama)
    db.commit()
    return added


def import_faces(db: Session, directory: Path = SEED_DIR) -> list[str]:
    """Memuat data wajah dari db/seed_data/wajah_*.json untuk siswa yang belum punya wajah.

    Hanya orang yang sudah menyetujui datanya masuk repo yang punya berkas di sana
    (dibuat dengan `python -m scripts.export_wajah --nama ...`). Aman diulang.
    """
    loaded: list[str] = []
    for path in sorted(directory.glob("wajah_*.json")):
        data = json.loads(path.read_text(encoding="utf-8"))
        siswa = db.scalar(select(Siswa).where(Siswa.nama == data["nama"]))
        if siswa is None:
            continue
        has_face = db.scalar(select(func.count()).select_from(WajahSiswa).where(WajahSiswa.siswa_id == siswa.id))
        if has_face:
            continue
        for template in data["templates"]:
            db.add(WajahSiswa(
                siswa_id=siswa.id, embedding=template["embedding"], model_version=template["model_version"],
            ))
        loaded.append(data["nama"])
    db.commit()
    return loaded


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--hapus-demo", action="store_true", help="hapus semua siswa demo seeder (selain siswa tim) lebih dulu")
    parser.add_argument("--yes", action="store_true", help="lewati konfirmasi untuk --hapus-demo")
    args = parser.parse_args()

    settings = get_settings()
    if settings.is_production:
        print("Menolak: skrip ini hanya untuk development (ENVIRONMENT=production).", file=sys.stderr)
        return 1

    url = make_url(settings.database_url)
    engine = build_engine(settings.database_url)
    with build_session_factory(engine)() as db:
        if db.scalar(text("SELECT to_regclass('public.users')")) is None:
            print("Tabel belum ada. Jalankan dulu: python -m scripts.init_db", file=sys.stderr)
            return 1

        if args.hapus_demo:
            target = f"{url.database} @ {url.host or url.query.get('host', 'lokal')}"
            prompt = (
                f"SEMUA siswa selain siswa tim (beserta absensi, nilai, dan wajahnya) di {target} akan dihapus. "
                "Ketik 'ya' untuk lanjut: "
            )
            if not args.yes and input(prompt) != "ya":
                print("Dibatalkan.")
                return 1
            print(f"Siswa demo dihapus: {remove_demo_students(db)}.")

        try:
            added = add_team(db, settings.parent_email_domain)
        except RuntimeError as error:
            print(str(error), file=sys.stderr)
            return 1

    with build_session_factory(engine)() as db:
        faces = import_faces(db)
    print("Siswa tim ditambahkan: " + (", ".join(added) if added else "tidak ada (sudah lengkap)") + ".")
    print("Data wajah dimuat untuk: " + (", ".join(faces) if faces else "tidak ada") + ".")
    print(f"Akun orang tua: password {seed.DEMO_PASSWORD}.")
    print("Siswa tanpa data wajah: daftarkan lewat aplikasi sebagai wali kelas (rina@sdn02.test).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
