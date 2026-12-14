"""Hitung metrik akurasi uji lapangan dari `scan_log.csv`.

Kolom `uji` pada log diisi penguji sebagai label kebenaran:
  * nama siswa asli  -> scan "genuine": benar (TP) bila hasil cocok ke nama itu.
  * "impostor"       -> scan "impostor": salah (FP) bila sistem mengenali siapa pun.
Baris tanpa label `uji` dilewati.

Metrik yang dicetak: TP, TN, FP, FN, akurasi, FAR (false acceptance rate), FRR (false
rejection rate), serta jumlah baris yang dipakai.

Pemakaian:
    python -m scripts.scan_metrics
    python -m scripts.scan_metrics uploads/scan_log.csv --kelas 5A
"""

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core.config import get_settings
from app.services.scan_eval import (  # noqa: F401 - `is_impostor` dipakai skrip kalibrasi
    evaluate,
    is_impostor,
    read_log,
    rows_for_class,
)
from app.services.scan_log_service import LOG_FILENAME


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument(
        "path",
        nargs="?",
        default=None,
        help="Berkas scan_log.csv (default: <media_dir>/scan_log.csv).",
    )
    parser.add_argument("--kelas", default=None, help="Hanya hitung baris untuk kelas ini.")
    args = parser.parse_args(argv)

    if args.path:
        path = Path(args.path)
    else:
        settings = get_settings()
        path = Path(settings.media_dir) / LOG_FILENAME
    if not path.exists():
        print(f"Berkas log tidak ditemukan: {path}")
        return 2

    rows = read_log(path)
    if args.kelas:
        rows = rows_for_class(rows, args.kelas)

    metrics = evaluate(rows)
    if metrics["total"] == 0:
        print("Tidak ada baris berlabel `uji`. Isi kolom itu saat uji pilot.")
        return 1

    print(f"Berkas      : {path}")
    if args.kelas:
        print(f"Kelas       : {args.kelas}")
    print(f"Baris dinilai: {metrics['total']}")
    print(f"TP / TN     : {metrics['tp']} / {metrics['tn']}")
    print(f"FP / FN     : {metrics['fp']} / {metrics['fn']}")
    print(f"Akurasi     : {metrics['accuracy'] * 100:.1f}%")
    print(f"FAR         : {metrics['far'] * 100:.1f}%")
    print(f"FRR         : {metrics['frr'] * 100:.1f}%")
    return 0


if __name__ == "__main__":
    sys.exit(main())
