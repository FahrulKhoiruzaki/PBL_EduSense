"""Catatan setiap pemindaian wajah ke CSV untuk evaluasi akurasi di lapangan.

Satu baris per pemindaian, ditambahkan ke `<media_dir>/scan_log.csv`. Berkas ini dipakai uji
pilot (mis. 5 siswa, 3 genuine + 2 impostor) untuk menghitung TP/TN/FP/FN, akurasi, FAR, dan
FRR lewat `scripts/scan_metrics.py`.

Kolom `uji` berisi label kebenaran yang diisi penguji (nama siswa asli atau "impostor"); bila
kosong, baris tersebut tidak dihitung oleh skrip metrik. Penulisan log bersifat best-effort:
kegagalan menulis tidak boleh menggagalkan absensi.
"""

import csv
import threading
from datetime import datetime
from pathlib import Path

from app.core.config import Settings

LOG_FILENAME = "scan_log.csv"
HEADER = [
    "waktu",
    "hasil",
    "kode",
    "siswa_id",
    "nama",
    "kelas",
    "nis",
    "skor",
    "status",
    "sumber",
    "uji",
]

_lock = threading.Lock()


def log_path(settings: Settings) -> Path:
    return Path(settings.media_dir) / LOG_FILENAME


def log_scan(
    settings: Settings,
    *,
    now: datetime,
    hasil: str,
    kode: str | None = None,
    siswa_id: int | None = None,
    nama: str | None = None,
    kelas: str | None = None,
    nis: str | None = None,
    skor: float | None = None,
    status: str | None = None,
    sumber: str | None = None,
    uji: str | None = None,
) -> None:
    """Tambahkan satu baris pemindaian. Tidak pernah melempar galat ke pemanggil."""
    path = log_path(settings)
    row = [
        now.isoformat(timespec="seconds"),
        hasil,
        kode or "",
        siswa_id if siswa_id is not None else "",
        nama or "",
        kelas or "",
        nis or "",
        f"{skor:.4f}" if skor is not None else "",
        status or "",
        sumber or "",
        (uji or "").strip(),
    ]
    try:
        with _lock:
            path.parent.mkdir(parents=True, exist_ok=True)
            is_new = not path.exists()
            with path.open("a", newline="", encoding="utf-8") as file:
                writer = csv.writer(file)
                if is_new:
                    writer.writerow(HEADER)
                writer.writerow(row)
    except Exception:  # noqa: BLE001 - log best-effort, absensi tidak boleh ikut gagal
        return
