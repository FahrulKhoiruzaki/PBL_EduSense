import io

import pytest
from PIL import Image

from app.services.face_service import find_best_match
from app.services.ml_service import (
    FaceNetEmbedder,
    InvalidImage,
    MockFaceEmbedder,
    laplacian_variance,
)


def test_sharpness_separates_flat_and_detailed_images():
    flat = Image.new("RGB", (160, 160), (120, 120, 120))
    noisy = Image.effect_noise((160, 160), 40).convert("RGB")
    assert laplacian_variance(flat) < FaceNetEmbedder.MIN_SHARPNESS
    assert laplacian_variance(noisy) > FaceNetEmbedder.MIN_SHARPNESS


def test_mock_embedder_is_deterministic_and_rejects_non_images():
    e = MockFaceEmbedder()
    buf = io.BytesIO()
    Image.new("RGB", (32, 32), "red").save(buf, "JPEG")
    assert e.embed(buf.getvalue()) == e.embed(buf.getvalue())
    with pytest.raises(InvalidImage):
        e.embed(b"bukan gambar sama sekali")


class _Rows:
    def __init__(self, rows):
        self._rows = rows

    def all(self):
        return self._rows


class _Db:
    def __init__(self, rows):
        self._rows = rows

    def execute(self, _stmt):
        return _Rows(self._rows)


def test_best_match_uses_best_photo_per_student_and_threshold():
    db = _Db([(1, [1.0, 0.0]), (1, [0.0, 1.0]), (2, [0.6, 0.8])])
    m = find_best_match(db, [1.0, 0.0], model_version="v", threshold=0.7)
    assert m is not None and m.siswa_id == 1
    assert find_best_match(db, [-1.0, 0.0], model_version="v", threshold=0.7) is None


def test_ambiguous_match_is_rejected_by_margin():
    # Siswa 1 dan 2 hampir sama mirip dengan query -> ambigu.
    db = _Db([(1, [1.0, 0.0]), (2, [0.98, 0.199])])
    assert find_best_match(db, [1.0, 0.0], model_version="v", threshold=0.7) is not None
    assert (
        find_best_match(db, [1.0, 0.0], model_version="v", threshold=0.7, min_margin=0.05) is None
    )
