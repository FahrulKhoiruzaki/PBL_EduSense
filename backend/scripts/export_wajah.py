"""Mengekspor data wajah (embedding) seorang siswa ke berkas JSON untuk dibagikan ke tim.

    python -m scripts.export_wajah --nama Alfan

Hasil: db/seed_data/wajah_<nama>.json, dibaca oleh `python -m scripts.seed_tim`.

PERINGATAN: embedding wajah adalah data biometrik dan repo ini publik. Ekspor HANYA data orang
yang sudah menyetujui datanya dimasukkan ke repo, lalu commit berkas hasilnya.
"""

import argparse
import json
import re
import sys
from pathlib import Path

from sqlalchemy import select

from app.core.config import get_settings
from app.core.database import build_engine, build_session_factory
from app.models import Siswa, WajahSiswa

SEED_DIR = Path(__file__).resolve().parent.parent / "db" / "seed_data"


def export_face(db, nama: str) -> list[dict]:
    siswa = db.scalar(select(Siswa).where(Siswa.nama == nama))
    if siswa is None:
        raise RuntimeError(f"Siswa {nama!r} tidak ditemukan.")
    rows = db.scalars(
        select(WajahSiswa).where(WajahSiswa.siswa_id == siswa.id).order_by(WajahSiswa.id)
    ).all()
    if not rows:
        raise RuntimeError(f"Siswa {nama!r} belum punya data wajah.")
    return [{"model_version": r.model_version, "embedding": [float(x) for x in r.embedding]} for r in rows]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--nama", required=True, help="nama siswa persis seperti di database")
    args = parser.parse_args()

    settings = get_settings()
    if settings.is_production:
        print("Menolak: hanya untuk development.", file=sys.stderr)
        return 1
    with build_session_factory(build_engine(settings.database_url))() as db:
        try:
            templates = export_face(db, args.nama)
        except RuntimeError as error:
            print(str(error), file=sys.stderr)
            return 1

    SEED_DIR.mkdir(parents=True, exist_ok=True)
    slug = re.sub(r"[^a-z0-9]+", "_", args.nama.lower()).strip("_")
    path = SEED_DIR / f"wajah_{slug}.json"
    path.write_text(json.dumps({"nama": args.nama, "templates": templates}), encoding="utf-8")
    print(f"{len(templates)} template wajah {args.nama} ditulis ke {path}")
    print("Berkas ini biometrik. Commit hanya bila orangnya setuju.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
