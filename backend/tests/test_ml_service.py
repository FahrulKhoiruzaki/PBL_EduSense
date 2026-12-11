import io

import pytest
from PIL import Image

from app.services.face_service import find_best_match
from app.services.ml_service import (
    FaceNetEmbedder,
    InvalidImage,
    MockFaceEmbedder,
    crop_face_box,
    laplacian_variance,
)


def test_sharpness_separates_flat_and_detailed_images():
    flat = Image.new("RGB", (160, 160), (120, 120, 120))
    noisy = Image.effect_noise((160, 160), 40).convert("RGB")
    assert laplacian_variance(flat) < FaceNetEmbedder.MIN_SHARPNESS
    assert laplacian_variance(noisy) > FaceNetEmbedder.MIN_SHARPNESS


def test_crop_box_margin_is_relative_to_face_size():
    # 140 px: margin total 20 px, jadi 10 px per sisi (sama dengan margin tetap lama).
    assert crop_face_box(100, 100, 240, 240, 1000, 1000) == (90, 90, 250, 250)
    # 40 px: margin menyusut mengikuti ukuran wajah.
    assert crop_face_box(100, 100, 140, 140, 1000, 1000) == (97, 97, 142, 142)
    # 200 px: margin melebar mengikuti ukuran wajah.
    assert crop_face_box(200, 200, 400, 400, 1000, 1000) == (185, 185, 414, 414)


def test_crop_box_is_clamped_to_image_bounds():
    assert crop_face_box(2, 3, 990, 995, 1000, 1000) == (0, 0, 1000, 1000)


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
