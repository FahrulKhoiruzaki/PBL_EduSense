import math
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import WajahSiswa


@dataclass(frozen=True)
class FaceMatch:
    siswa_id: int
    similarity: float


def cosine_similarity(a: list[float], b: list[float]) -> float:
    if len(a) != len(b):
        return -1.0
    dot = sum(x * y for x, y in zip(a, b))
    norm = math.sqrt(sum(x * x for x in a)) * math.sqrt(sum(y * y for y in b))
    return dot / norm if norm else -1.0


def _similarities(query: list[float], stored: list[list[float]]) -> list[float]:
    """Kemiripan kosinus `query` dengan setiap vektor, sekaligus.

    Memakai satu perkalian matriks NumPy bila tersedia; tanpa NumPy jatuh ke
    `cosine_similarity` per vektor dengan hasil yang sama. Vektor yang dimensinya
    tidak cocok atau bernorma nol diberi -1 (tidak pernah lolos ambang batas).
    """
    if not stored:
        return []
    try:
        import numpy as np
    except ImportError:  # pragma: no cover - numpy terpasang di server produksi
        return [cosine_similarity(query, vector) for vector in stored]

    dim = len(query)
    similarities = np.full(len(stored), -1.0, dtype=np.float64)
    usable = [i for i, vector in enumerate(stored) if len(vector) == dim]
    if not usable or dim == 0:
        return similarities.tolist()

    matrix = np.asarray([stored[i] for i in usable], dtype=np.float64)
    vector = np.asarray(query, dtype=np.float64)
    with np.errstate(divide="ignore", invalid="ignore"):
        values = (matrix @ vector) / (np.linalg.norm(matrix, axis=1) * np.linalg.norm(vector))
    values[~np.isfinite(values)] = -1.0
    similarities[usable] = values
    return similarities.tolist()


def rank_matches(db: Session, embedding: list[float], *, model_version: str) -> list[FaceMatch]:
    """Semua siswa dengan kemiripan terbaik per siswa, urut dari yang paling mirip.

    Satu siswa bisa punya beberapa foto; hanya skor tertingginya yang dipakai.
    """
    rows = db.execute(
        select(WajahSiswa.siswa_id, WajahSiswa.embedding).where(
            WajahSiswa.model_version == model_version
        )
    ).all()
    if not rows:
        return []

    similarities = _similarities(embedding, [stored for _, stored in rows])
    per_student: dict[int, float] = {}
    for (siswa_id, _), similarity in zip(rows, similarities):
        if similarity > per_student.get(siswa_id, -2.0):
            per_student[siswa_id] = similarity
    return [
        FaceMatch(siswa_id, similarity)
        for siswa_id, similarity in sorted(
            per_student.items(), key=lambda kv: kv[1], reverse=True
        )
    ]


def accepted_match(
    ranked: list[FaceMatch],
    *,
    threshold: float,
    min_margin: float = 0.0,
) -> FaceMatch | None:
    """Peringkat teratas bila lolos ambang batas dan cukup unggul atas peringkat kedua."""
    if not ranked:
        return None
    best = ranked[0]
    if best.similarity < threshold:
        return None
    if min_margin > 0 and len(ranked) > 1 and best.similarity - ranked[1].similarity < min_margin:
        return None
    return best


def find_best_match(
    db: Session,
    embedding: list[float],
    *,
    model_version: str,
    threshold: float,
    min_margin: float = 0.0,
) -> FaceMatch | None:
    """Siswa dengan kemiripan tertinggi, atau None.

    None bila tidak ada yang mencapai `threshold`, atau bila siswa terbaik hanya unggul kurang
    dari `min_margin` atas siswa lain (hasil ambigu, mencegah salah catat hadir).
    """
    return accepted_match(
        rank_matches(db, embedding, model_version=model_version),
        threshold=threshold,
        min_margin=min_margin,
    )
