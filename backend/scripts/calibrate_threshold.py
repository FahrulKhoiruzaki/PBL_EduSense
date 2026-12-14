"""Sarankan ambang batas kemiripan wajah dari `scan_log.csv` yang sudah berlabel.

Log pemindaian mencatat `skor` (kemiripan terbaik, termasuk pada pemindaian yang
ditolak), `sumber` (embedding dari HP atau foto yang diproses backend), dan `uji`
(label kebenaran dari penguji). Skrip ini menyapu ambang batas dan, untuk setiap
sumber, memilih nilai dengan akurasi seimbang terbaik antara menerima pemindaian
genuine dan menolak impostor.

Enrollment backend memakai MTCNN sedangkan pemindaian di HP memakai ML Kit, jadi
sebaran skor keduanya bisa berbeda. Karena itu saran dihitung per `sumber`, bukan
satu angka untuk semua.

Pemakaian:
    python -m scripts.calibrate_threshold
    python -m scripts.calibrate_threshold uploads/scan_log.csv --kelas 5A
    python -m scripts.calibrate_threshold --sumber foto
"""

import argparse
import csv
import math
import sys
from dataclasses import dataclass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core.config import get_settings
from app.services.scan_log_service import LOG_FILENAME
from scripts.scan_metrics import is_impostor


@dataclass(frozen=True)
class Sample:
    """Satu pemindaian berlabel yang bisa dipakai menyapu ambang batas."""

    genuine: bool
    score: float
    correct_identity: bool


@dataclass(frozen=True)
class Metrics:
    total: int
    tp: int
    tn: int
    fp: int
    fn: int
    wrong_identity: int
    accuracy: float
    balanced: float
    far: float
    frr: float


@dataclass(frozen=True)
class Suggestion:
    threshold: float
    metrics: Metrics


def make_sample(row: dict[str, str]) -> Sample | None:
    """Baris log menjadi sampel, atau None bila tidak berlabel/skor tidak valid."""
    label = row.get("uji", "").strip()
    if not label:
        return None
    try:
        score = float(row.get("skor", "").strip())
    except ValueError:
        return None
    if not math.isfinite(score):
        return None

    if is_impostor(label):
        return Sample(genuine=False, score=score, correct_identity=False)

    # Nama kosong berarti sistem menolak; identitas terbaiknya tidak tercatat,
    # jadi diasumsikan benar bila ambang batasnya diturunkan.
    name = row.get("nama", "").strip()
    return Sample(
        genuine=True,
        score=score,
        correct_identity=not name or name.lower() == label.lower(),
    )


def samples_from_rows(rows: list[dict[str, str]]) -> list[Sample]:
    return [sample for row in rows if (sample := make_sample(row)) is not None]


def evaluate(samples: list[Sample], threshold: float) -> Metrics:
    tp = tn = fp = fn = wrong = 0
    for sample in samples:
        accepted = sample.score >= threshold
        if sample.genuine:
            if not accepted:
                fn += 1
            elif sample.correct_identity:
                tp += 1
            else:
                # Diterima tetapi sebagai siswa lain: tetap kegagalan pengenalan.
                wrong += 1
                fn += 1
        elif accepted:
            fp += 1
        else:
            tn += 1

    total = tp + tn + fp + fn
    genuine = tp + fn
    impostor = tn + fp
    tpr = tp / genuine if genuine else 0.0
    tnr = tn / impostor if impostor else 0.0
    return Metrics(
        total=total,
        tp=tp,
        tn=tn,
        fp=fp,
        fn=fn,
        wrong_identity=wrong,
        accuracy=(tp + tn) / total if total else 0.0,
        balanced=(tpr + tnr) / 2,
        far=fp / impostor if impostor else 0.0,
        frr=fn / genuine if genuine else 0.0,
    )


def suggest(samples: list[Sample]) -> Suggestion | None:
    """Ambang batas dengan akurasi seimbang terbaik; seri -> ambang lebih tinggi."""
    if not samples:
        return None
    scores = sorted({sample.score for sample in samples})
    # Kandidat di atas skor tertinggi berarti semua pemindaian ditolak.
    candidates = [*scores, scores[-1] + 1e-6]
    best: Suggestion | None = None
    for threshold in candidates:
        metrics = evaluate(samples, threshold)
        key = (metrics.balanced, metrics.accuracy, threshold)
        if best is None:
            best = Suggestion(threshold, metrics)
            continue
        best_key = (best.metrics.balanced, best.metrics.accuracy, best.threshold)
        if key > best_key:
            best = Suggestion(threshold, metrics)
    return best


def _print_group(name: str, samples: list[Sample], current: float) -> None:
    suggestion = suggest(samples)
    if suggestion is None:
        print(f"\n[{name}] tidak ada baris berlabel.")
        return
    genuine = sum(sample.genuine for sample in samples)
    metrics = suggestion.metrics
    print(f"\n[{name}] {len(samples)} baris ({genuine} genuine, {len(samples) - genuine} impostor)")
    print(f"  Ambang sekarang : {current:.4f}")
    print(f"  Saran ambang    : {suggestion.threshold:.4f}")
    print(f"  TP / TN         : {metrics.tp} / {metrics.tn}")
    print(f"  FP / FN         : {metrics.fp} / {metrics.fn}")
    print(f"  Identitas salah : {metrics.wrong_identity}")
    print(f"  Akurasi         : {metrics.accuracy * 100:.1f}%")
    print(f"  Akurasi seimbang: {metrics.balanced * 100:.1f}%")
    print(f"  FAR             : {metrics.far * 100:.1f}%")
    print(f"  FRR             : {metrics.frr * 100:.1f}%")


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
    parser.add_argument(
        "--sumber", default=None, choices=["foto", "embedding"], help="Hanya satu sumber."
    )
    args = parser.parse_args(argv)

    settings = get_settings()
    path = Path(args.path) if args.path else Path(settings.media_dir) / LOG_FILENAME
    if not path.exists():
        print(f"Berkas log tidak ditemukan: {path}")
        return 2

    with path.open(newline="", encoding="utf-8") as file:
        rows = list(csv.DictReader(file))
    if args.kelas:
        rows = [r for r in rows if r.get("kelas", "").strip().lower() == args.kelas.lower()]
    if args.sumber:
        rows = [r for r in rows if r.get("sumber", "").strip() == args.sumber]

    by_source: dict[str, list[dict[str, str]]] = {}
    for row in rows:
        source = row.get("sumber", "").strip() or "tidak-diketahui"
        by_source.setdefault(source, []).append(row)

    print(f"Berkas       : {path}")
    if args.kelas:
        print(f"Kelas        : {args.kelas}")
    print(f"Ambang batas : {settings.face_match_threshold:.4f} (settings)")

    found = False
    for source in sorted(by_source):
        samples = samples_from_rows(by_source[source])
        if not samples:
            continue
        found = True
        _print_group(source, samples, settings.face_match_threshold)
    if not found:
        print("Tidak ada baris berlabel `uji` dengan skor. Isi kolom itu saat uji pilot.")
        return 1
    print(
        "\nCatatan: skor berasal dari log, bukan pengukuran ulang. Wajah siswa "
        "sebaiknya didaftarkan lewat jalur yang sama dengan pemindaiannya."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
