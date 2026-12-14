"""Evaluasi akurasi pemindaian wajah dari `<media_dir>/scan_log.csv`.

Pembacaan log dipakai endpoint rekap Excel di portal guru; rumus TP/TN/FP/FN di sini dipakai
`scripts/scan_metrics.py` dan `scripts/calibrate_threshold.py`.

Kolom `uji` pada log diisi penguji sebagai label kebenaran:
  * nama siswa asli  -> scan "genuine": benar (TP) bila hasil cocok ke nama itu.
  * "impostor"       -> scan "impostor": salah (FP) bila sistem mengenali siapa pun.
Baris tanpa label `uji` dilewati.

Pembacaan log bersifat best-effort: berkas hilang, terkunci, atau rusak menghasilkan daftar
kosong, bukan galat, agar unduhan rekap kehadiran tidak ikut gagal.
"""

import csv
from pathlib import Path

IMPOSTOR_LABELS = {"impostor", "imposter", "palsu", "asing", "bukan-siswa"}


def is_impostor(label: str) -> bool:
    return label.strip().lower() in IMPOSTOR_LABELS


def is_recognized(row: dict[str, str]) -> bool:
    """Sistem menganggap pemindaian ini cocok dengan siswa terdaftar."""
    return row.get("hasil", "").strip() in {"cocok", "duplikat"}


def evaluate(rows: list[dict[str, str]]) -> dict[str, float | int]:
    """Hitung TP, TN, FP, FN, akurasi, FAR, dan FRR dari baris berlabel `uji`."""
    tp = tn = fp = fn = 0
    for row in rows:
        label = row.get("uji", "").strip()
        if not label:
            continue
        recognized = is_recognized(row)
        if is_impostor(label):
            fp += recognized
            tn += not recognized
        else:
            match = recognized and row.get("nama", "").strip().lower() == label.lower()
            tp += match
            fn += not match

    total = tp + tn + fp + fn
    genuine = tp + fn
    impostor = tn + fp
    return {
        "total": total,
        "tp": tp,
        "tn": tn,
        "fp": fp,
        "fn": fn,
        "accuracy": (tp + tn) / total if total else 0.0,
        "far": fp / impostor if impostor else 0.0,
        "frr": fn / genuine if genuine else 0.0,
    }


def read_log(path: Path) -> list[dict[str, str]]:
    """Baca seluruh baris log. Berkas tidak ada atau rusak berarti daftar kosong."""
    try:
        with path.open(newline="", encoding="utf-8") as file:
            return [dict(row) for row in csv.DictReader(file)]
    except (OSError, csv.Error, UnicodeDecodeError):
        return []


def rows_for_class(rows: list[dict[str, str]], kode: str) -> list[dict[str, str]]:
    """Saring baris milik satu kelas (nama kolom `kelas`, tanpa peduli huruf besar)."""
    target = kode.strip().lower()
    return [row for row in rows if row.get("kelas", "").strip().lower() == target]
