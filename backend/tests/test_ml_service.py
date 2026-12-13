import io

import numpy as np
import pytest
from PIL import Image, ImageDraw

from app.services.face_service import (
    _similarities,
    accepted_match,
    cosine_similarity,
    find_best_match,
    rank_matches,
)
from app.services.ml_service import (
    MIN_SHARPNESS,
    FaceQuality,
    InvalidImage,
    MockFaceEmbedder,
    _resize_crop,
    aligned_face_crop,
    crop_face_box,
    eye_roll_degrees,
    laplacian_variance,
    quality_problem,
    select_guide_face,
)


def test_sharpness_separates_flat_and_detailed_images():
    flat = Image.new("RGB", (160, 160), (120, 120, 120))
    noisy = Image.effect_noise((160, 160), 40).convert("RGB")
    assert laplacian_variance(flat) < MIN_SHARPNESS
    assert laplacian_variance(noisy) > MIN_SHARPNESS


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


def test_guide_face_is_the_one_nearest_the_center_not_the_largest():
    # Wajah besar di pojok kiri atas vs wajah sedang tepat di tengah.
    boxes = [(10, 10, 110, 110), (120, 120, 280, 280)]
    assert select_guide_face(boxes, image_width=400, image_height=400) == 1

    # Dua wajah sama besar: yang di tengah menang.
    boxes = [(10, 10, 110, 110), (150, 150, 250, 250)]
    assert select_guide_face(boxes, image_width=400, image_height=400) == 1


def test_guide_face_breaks_exact_ties_by_detector_probability():
    boxes = [(150, 150, 250, 250), (150, 150, 250, 250)]
    assert select_guide_face(boxes, image_width=400, image_height=400, weights=[0.3, 0.9]) == 1


def test_eye_roll_is_order_independent_and_ignores_tiny_distances():
    assert eye_roll_degrees((10, 10), (10, 10)) is None
    assert eye_roll_degrees((0, 0), (10, 10)) == pytest.approx(45.0)
    assert eye_roll_degrees((10, 10), (0, 0)) == pytest.approx(45.0)
    assert eye_roll_degrees((0, 0), (10, -10)) == pytest.approx(-45.0)
    # Garis mata tegak dinormalkan ke 90 derajat, bukan -90.
    assert eye_roll_degrees((0, 0), (0, 10)) == pytest.approx(90.0)
    assert eye_roll_degrees((0, 10), (0, 0)) == pytest.approx(90.0)


def _eye_line_image() -> Image.Image:
    img = Image.new("RGB", (400, 400), (255, 255, 255))
    ImageDraw.Draw(img).line([(100, 150), (300, 250)], fill=(0, 0, 0), width=7)
    return img


def _line_row_spread(crop: Image.Image) -> float:
    """Sebaran baris rata-rata piksel gelap per kolom; kecil berarti garis horizontal."""
    gray = np.asarray(crop.convert("L"))
    rows = []
    for x in range(40, 120):
        dark = np.flatnonzero(gray[:, x] < 100)
        if len(dark):
            rows.append(float(dark.mean()))
    return float(np.std(rows))


def test_aligned_crop_levels_a_tilted_eye_line():
    img = _eye_line_image()
    box = crop_face_box(100, 140, 300, 260, 400, 400)

    aligned = aligned_face_crop(img, box, left_eye=(100, 150), right_eye=(300, 250))
    plain = _resize_crop(img, box, 160)

    assert aligned.size == (160, 160)
    assert _line_row_spread(aligned) < 2.5
    assert _line_row_spread(plain) > 10


def _pattern(size: int = 200) -> Image.Image:
    img = Image.new("RGB", (size, size))
    pixels = img.load()
    for y in range(size):
        for x in range(size):
            pixels[x, y] = ((x * 3) % 256, (y * 5) % 256, ((x + y) * 7) % 256)
    return img


def test_aligned_crop_falls_back_to_a_plain_crop_for_flat_eyes_and_borders():
    img = _pattern()
    box = (60, 60, 140, 140)
    plain = _resize_crop(img, box, 160)

    flat = aligned_face_crop(img, box, left_eye=(70, 100), right_eye=(130, 100))
    assert flat.tobytes() == plain.tobytes()

    # Wajah menempel tepi: potongan rotasi tidak utuh, jadi crop biasa.
    near_border = (0, 0, 100, 100)
    tilted = aligned_face_crop(img, near_border, left_eye=(20, 40), right_eye=(80, 60))
    assert tilted.tobytes() == _resize_crop(img, near_border, 160).tobytes()


def test_quality_gate_reports_the_first_failing_metric():
    assert (
        quality_problem(FaceQuality(brightness=10, contrast=30, sharpness=100))
        == "Cari cahaya yang lebih terang"
    )
    assert (
        quality_problem(FaceQuality(brightness=250, contrast=30, sharpness=100))
        == "Kurangi cahaya langsung ke wajah"
    )
    assert (
        quality_problem(FaceQuality(brightness=120, contrast=5, sharpness=100))
        == "Cari latar belakang yang lebih kontras"
    )
    assert (
        quality_problem(FaceQuality(brightness=120, contrast=30, sharpness=5))
        == "Tahan posisi, gambar sedikit buram"
    )
    assert quality_problem(FaceQuality(brightness=120, contrast=30, sharpness=100)) is None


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


def test_rank_matches_orders_students_by_their_best_photo():
    db = _Db([(1, [1.0, 0.0]), (1, [0.0, 1.0]), (2, [0.6, 0.8])])
    ranked = rank_matches(db, [1.0, 0.0], model_version="v")
    assert [(m.siswa_id, round(m.similarity, 4)) for m in ranked] == [(1, 1.0), (2, 0.6)]


def test_accepted_match_applies_threshold_and_margin_to_a_ranking():
    ranked = rank_matches(_Db([(1, [1.0, 0.0]), (2, [0.98, 0.199])]), [1.0, 0.0], model_version="v")
    assert accepted_match(ranked, threshold=0.7) is not None
    assert accepted_match(ranked, threshold=0.7, min_margin=0.05) is None
    assert accepted_match(ranked, threshold=1.0001) is None
    assert accepted_match([], threshold=0.7) is None


def test_batch_similarities_match_scalar_cosine_for_odd_vectors():
    query = [0.6, 0.8, 0.0]
    stored = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.6, 0.8, 0.0], [0.0, 0.0, 0.0], [1.0, 0.0]]
    batch = _similarities(query, stored)
    scalar = [cosine_similarity(query, vector) for vector in stored]
    assert batch == pytest.approx(scalar)
