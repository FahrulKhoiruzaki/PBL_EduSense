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
    rows = db.execute(
        select(WajahSiswa.siswa_id, WajahSiswa.embedding).where(
            WajahSiswa.model_version == model_version
        )
    ).all()

    per_student: dict[int, float] = {}
    for siswa_id, stored in rows:
        similarity = cosine_similarity(embedding, stored)
        if similarity > per_student.get(siswa_id, -2.0):
            per_student[siswa_id] = similarity
    if not per_student:
        return None

    ranked = sorted(per_student.items(), key=lambda kv: kv[1], reverse=True)
    best_id, best_sim = ranked[0]
    if best_sim < threshold:
        return None
    if min_margin > 0 and len(ranked) > 1 and best_sim - ranked[1][1] < min_margin:
        return None
    return FaceMatch(best_id, best_sim)
