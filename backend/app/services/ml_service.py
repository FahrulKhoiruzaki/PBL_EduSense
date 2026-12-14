"""Layanan machine learning untuk pengenalan wajah.

SAAT INI hanya placeholder: `MockFaceEmbedder` menghasilkan vektor deterministik dari isi
file gambar (bukan dari wajah). Foto yang sama persis akan "cocok", foto lain dari orang yang
sama TIDAK. Ini cukup untuk menguji alur pendaftaran, pemindaian, dan pencatatan absensi,
tetapi tidak boleh dipakai untuk absensi sungguhan.

Titik sambung untuk model sungguhan:
  * `FaceEmbedder.embed` -> ganti dengan FaceNet (deteksi wajah + embedding 128/512-d).
    Lemparkan `NoFaceDetected` bila tidak ada wajah di gambar.
  * `model_version` harus berubah setiap model diganti. Embedding hanya dibandingkan dengan
    embedding berversi sama, sehingga model baru butuh pendaftaran ulang wajah.
  * Klasifikasi tambahan (misalnya scikit-learn) ditambahkan sebagai layanan terpisah di sini.
"""

import hashlib
import io
import math
import os
import random
import threading
from dataclasses import dataclass
from typing import Protocol

EMBEDDING_DIM = 128

# Gerbang kualitas crop wajah. Nilainya SAMA dengan aplikasi
# (`faceGuideMinBrightness` dkk. di lib/core/ml/face_guide.dart) supaya foto yang
# diterima/ditolak di layar sama dengan yang diterima/ditolak backend.
MIN_BRIGHTNESS = 40.0
MAX_BRIGHTNESS = 215.0
MIN_CONTRAST = 18.0
MIN_SHARPNESS = 15.0

# Pemilihan wajah: SAMA dengan `selectGuideFace` di aplikasi. Wajah dipilih yang
# paling dekat pusat frame, bukan yang terbesar, karena wajah terbesar bisa saja
# orang yang lewat di latar belakang.
GUIDE_MIN_WIDTH = 0.20
GUIDE_SMALL_RATIO = 0.6
GUIDE_WIDTH_REWARD = 0.20
GUIDE_SMALL_PENALTY = 0.35

# Kemiringan garis mata di bawah ini tidak dikoreksi; crop biasa lebih cepat.
ALIGN_MIN_ROLL_DEG = 1.0

# Versi embedding FaceNet. Dipakai bersama oleh backend (FaceNetEmbedder) dan model TFLite di HP
# (notebook 00 Bagian 10): bobot dan praproses identik, jadi embedding keduanya sebanding.
# Ganti HANYA bila bobot atau praproses berubah; wajah harus didaftarkan ulang setelahnya.
FACENET_MODEL_VERSION = "facenet-vggface2-512-v1"
FACENET_EMBEDDING_DIM = 512


class FaceError(Exception):
    pass


class InvalidImage(FaceError):
    """Berkas bukan gambar JPEG, PNG, atau WebP yang valid."""


class NoFaceDetected(FaceError):
    """Tidak ada wajah yang dapat dikenali pada gambar."""


class InvalidEmbedding(FaceError):
    """Embedding kiriman aplikasi bukan vektor FaceNet 512-d yang valid."""


class FaceEmbedder(Protocol):
    model_version: str

    def embed(self, image: bytes) -> list[float]: ...


def detect_image_type(data: bytes) -> str | None:
    if data.startswith(b"\xff\xd8\xff"):
        return "jpeg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    return None


def crop_face_box(
    x1: float,
    y1: float,
    x2: float,
    y2: float,
    image_width: int,
    image_height: int,
    *,
    image_size: int = 160,
    margin: int = 20,
) -> tuple[int, int, int, int]:
    """Kotak crop dengan margin proporsional, sama dengan `facenet_pytorch.extract_face`.

    `extract_face` melebarkan kotak sebesar `margin * sisi / (image_size - margin)` lalu
    membaginya dua per sisi. Margin jadi ikut ukuran wajah, bukan piksel tetap, sehingga
    framing crop identik dengan notebook 00 Bagian 3.
    """
    scale = margin / (image_size - margin)
    half_w = (x2 - x1) * scale / 2
    half_h = (y2 - y1) * scale / 2
    return (
        max(0, int(x1 - half_w)),
        max(0, int(y1 - half_h)),
        min(image_width, int(x2 + half_w)),
        min(image_height, int(y2 + half_h)),
    )


def select_guide_face(
    boxes,
    *,
    image_width: int,
    image_height: int,
    weights=None,
) -> int:
    """Indeks wajah yang paling dekat pusat panduan, bukan wajah terbesar.

    Rumusnya sama dengan `selectGuideFace` di aplikasi: jarak pusat wajah ke pusat
    frame, dikurangi sedikit untuk wajah yang lebar, ditambah penalti untuk wajah
    sangat kecil (biasanya orang di latar belakang). `weights` (probabilitas
    detektor) hanya dipakai memecah nilai yang sama.
    """
    best = 0
    best_score = math.inf
    best_weight = -math.inf
    for i, (x1, y1, x2, y2) in enumerate(boxes):
        width = (float(x2) - float(x1)) / image_width
        center_x = (float(x1) + float(x2)) / 2 / image_width
        center_y = (float(y1) + float(y2)) / 2 / image_height
        distance = math.hypot(center_x - 0.5, center_y - 0.5)
        small = width < GUIDE_MIN_WIDTH * GUIDE_SMALL_RATIO
        score = (
            distance
            - GUIDE_WIDTH_REWARD * min(width, 0.5)
            + (GUIDE_SMALL_PENALTY if small else 0.0)
        )
        weight = float(weights[i]) if weights is not None and i < len(weights) else 0.0
        if score < best_score or (score == best_score and weight > best_weight):
            best = i
            best_score = score
            best_weight = weight
    return best


def eye_roll_degrees(
    first_eye: tuple[float, float],
    second_eye: tuple[float, float],
) -> float | None:
    """Kemiringan garis mata dalam derajat (-90..90], atau None bila terlalu dekat.

    Urutan kedua titik tidak penting: membaliknya hanya menambah 180 derajat, lalu
    dinormalkan kembali ke rentang yang sama. Nilai positif berarti mata di sisi
    kanan gambar lebih rendah; crop diputar sebesar nilai ini agar garis mata
    kembali horizontal.
    """
    dx = float(second_eye[0]) - float(first_eye[0])
    dy = float(second_eye[1]) - float(first_eye[1])
    if abs(dx) < 1 and abs(dy) < 1:
        return None

    angle = math.degrees(math.atan2(dy, dx))
    if angle > 90:
        angle -= 180
    elif angle <= -90:
        angle += 180
    return angle


def aligned_face_crop(
    img,
    box: tuple[int, int, int, int],
    *,
    left_eye: tuple[float, float] | None = None,
    right_eye: tuple[float, float] | None = None,
    size: int = 160,
    min_roll_deg: float = ALIGN_MIN_ROLL_DEG,
):
    """Crop wajah `size` x `size` dengan kemiringan kepala dikoreksi dari posisi mata.

    Sama dengan `alignedFaceCrop` di aplikasi: kotak deteksi diperlebar dengan margin
    proporsional, lalu potongan kecil di sekitar wajah diputar agar garis mata
    horizontal sebelum dipotong tepat di tengah dan diperkecil. Bila wajah terlalu
    dekat tepi gambar sehingga potongan rotasi tidak utuh, dipakai crop biasa.
    """
    from PIL import Image

    left, top, right, bottom = box
    width = right - left
    height = bottom - top
    if width <= 0 or height <= 0:
        return None

    roll = None
    if left_eye is not None and right_eye is not None:
        roll = eye_roll_degrees(left_eye, right_eye)
    if roll is None or abs(roll) < min_roll_deg:
        return _resize_crop(img, box, size)

    center_x = (left + right) / 2
    center_y = (top + bottom) / 2
    half = math.ceil(math.hypot(width, height) / 2) + 2
    patch_left = round(center_x - half)
    patch_top = round(center_y - half)
    side = half * 2
    if (
        patch_left < 0
        or patch_top < 0
        or patch_left + side > img.width
        or patch_top + side > img.height
    ):
        return _resize_crop(img, box, size)

    patch = img.crop((patch_left, patch_top, patch_left + side, patch_top + side))
    # PIL memutar berlawanan arah jarum jam untuk sudut positif.
    rotated = patch.rotate(roll, resample=Image.Resampling.BILINEAR, expand=True)

    # Pusat rotasi tetap di tengah kanvas, jadi crop seukuran kotak margin di
    # tengah kanvas berisi wajah yang sudah tegak.
    crop_left = round((rotated.width - width) / 2)
    crop_top = round((rotated.height - height) / 2)
    crop_left = min(max(crop_left, 0), max(0, rotated.width - width))
    crop_top = min(max(crop_top, 0), max(0, rotated.height - height))
    crop = rotated.crop((crop_left, crop_top, crop_left + width, crop_top + height))
    return crop.resize((size, size), Image.Resampling.BILINEAR)


def _resize_crop(img, box: tuple[int, int, int, int], size: int):
    from PIL import Image

    return img.crop(box).resize((size, size), Image.Resampling.BILINEAR)


@dataclass(frozen=True)
class FaceQuality:
    """Kecerahan, kontras, dan ketajaman crop wajah skala abu-abu."""

    brightness: float
    contrast: float
    sharpness: float


def image_quality(img) -> FaceQuality:
    """Metrik kualitas crop, sama dengan `imageMetrics` di aplikasi."""
    import numpy as np

    gray = np.asarray(img.convert("L"), dtype=np.float64)
    return FaceQuality(
        brightness=float(gray.mean()),
        contrast=float(gray.std()),
        sharpness=laplacian_variance(img),
    )


def quality_problem(quality: FaceQuality) -> str | None:
    """Pesan masalah kualitas, atau None bila crop lolos semua gerbang.

    Urutannya sama dengan `faceQualityProblem` di aplikasi: kecerahan, kontras,
    lalu ketajaman.
    """
    if quality.brightness < MIN_BRIGHTNESS:
        return "Cari cahaya yang lebih terang"
    if quality.brightness > MAX_BRIGHTNESS:
        return "Kurangi cahaya langsung ke wajah"
    if quality.contrast < MIN_CONTRAST:
        return "Cari latar belakang yang lebih kontras"
    if quality.sharpness < MIN_SHARPNESS:
        return "Tahan posisi, gambar sedikit buram"
    return None


class FaceNetEmbedder:
    """FaceNet (InceptionResnetV1, bobot vggface2) + MTCNN, sama dengan notebook 00 (Bagian 3 dan 4).

    Pipeline: MTCNN (margin 20 proporsional, probabilitas wajah >= 0,90, wajah terdekat pusat
    panduan seperti aplikasi) -> crop RGB 160x160 dengan margin relatif seperti `extract_face`
    dan kemiringan kepala dikoreksi dari posisi mata -> gerbang kecerahan/kontras/ketajaman
    yang sama dengan aplikasi -> standardisasi (x - 127.5) / 128 -> embedding 512-d yang
    dinormalisasi L2.

    Butuh `torch`, `torchvision`, `facenet-pytorch` (lihat requirements-ml.txt); model dimuat
    saat pemakaian pertama agar server tanpa fitur wajah tetap cepat menyala.
    """

    model_version = FACENET_MODEL_VERSION
    IMAGE_SIZE = 160
    MARGIN = 20
    MIN_FACE_PROB = 0.90
    MAX_IMAGE_SIDE = 1600
    # Wajah terlalu kecil menghasilkan embedding yang tidak andal.
    MIN_FACE_PX = 60

    def __init__(self) -> None:
        self._mtcnn = None
        self._facenet = None
        self._lock = threading.Lock()

    def _load(self) -> None:
        if self._facenet is not None:
            return
        with self._lock:
            if self._facenet is not None:
                return
            try:
                import torch
                from facenet_pytorch import MTCNN, InceptionResnetV1
            except ImportError as exc:  # pragma: no cover - bergantung pada lingkungan
                raise RuntimeError(
                    "FACE_EMBEDDER=facenet butuh paket ML: pip install -r requirements-ml.txt"
                ) from exc
            torch.set_num_threads(max(1, min(4, os.cpu_count() or 1)))
            self._mtcnn = MTCNN(
                image_size=self.IMAGE_SIZE,
                margin=self.MARGIN,
                min_face_size=20,
                thresholds=[0.6, 0.7, 0.7],
                factor=0.709,
                post_process=False,
                keep_all=True,
                device="cpu",
            )
            self._facenet = InceptionResnetV1(pretrained="vggface2").eval()

    def embed(self, image: bytes) -> list[float]:
        if detect_image_type(image) is None or len(image) < 16:
            raise InvalidImage("Berkas bukan gambar yang valid.")
        self._load()

        import numpy as np
        import torch
        from PIL import Image, ImageOps, UnidentifiedImageError

        try:
            with Image.open(io.BytesIO(image)) as opened:
                img = ImageOps.exif_transpose(opened).convert("RGB")
        except (UnidentifiedImageError, OSError, ValueError) as exc:
            raise InvalidImage("Berkas bukan gambar yang valid.") from exc

        longest = max(img.size)
        if longest > self.MAX_IMAGE_SIDE:
            scale = self.MAX_IMAGE_SIDE / longest
            img = img.resize(
                (max(1, round(img.width * scale)), max(1, round(img.height * scale))),
                Image.Resampling.LANCZOS,
            )

        with self._lock:
            boxes, probs, landmarks = self._mtcnn.detect(img, landmarks=True)
        if boxes is None or probs is None:
            raise NoFaceDetected("Tidak ada wajah pada gambar.")

        boxes = np.asarray(boxes, dtype=np.float64)
        probs = np.asarray(probs, dtype=np.float64)
        if boxes.size == 0 or probs.size == 0:
            raise NoFaceDetected("Tidak ada wajah pada gambar.")
        ok = np.isfinite(boxes).all(axis=1) & np.isfinite(probs) & (probs >= self.MIN_FACE_PROB)
        points = None
        if landmarks is not None:
            raw_points = np.asarray(landmarks, dtype=np.float64)
            if (
                raw_points.ndim == 3
                and raw_points.shape[0] == len(probs)
                and raw_points.shape[1] >= 2
            ):
                points = raw_points
                ok &= np.isfinite(points).reshape(len(points), -1).all(axis=1)
        if not ok.any():
            raise NoFaceDetected("Tidak ada wajah yang cukup jelas pada gambar.")
        boxes = boxes[ok]
        probs = probs[ok]
        points = points[ok] if points is not None else None

        # Wajah terdekat pusat panduan (sama dengan aplikasi), bukan yang terbesar.
        index = select_guide_face(
            boxes, image_width=img.width, image_height=img.height, weights=probs
        )
        x1, y1, x2, y2 = boxes[index]
        if min(x2 - x1, y2 - y1) < self.MIN_FACE_PX:
            raise NoFaceDetected("Wajah terlalu kecil. Dekatkan kamera.")

        # Margin proporsional terhadap ukuran wajah, lalu luruskan garis mata
        # sebelum 160x160 (sama dengan pipeline aplikasi).
        box = crop_face_box(
            float(x1),
            float(y1),
            float(x2),
            float(y2),
            img.width,
            img.height,
            image_size=self.IMAGE_SIZE,
            margin=self.MARGIN,
        )
        left_eye = right_eye = None
        if points is not None and points.ndim == 3 and points.shape[1] >= 2:
            left_eye = (float(points[index][0][0]), float(points[index][0][1]))
            right_eye = (float(points[index][1][0]), float(points[index][1][1]))
        crop = aligned_face_crop(
            img,
            box,
            left_eye=left_eye,
            right_eye=right_eye,
            size=self.IMAGE_SIZE,
        )
        if crop is None:
            raise NoFaceDetected("Wajah terlalu kecil. Dekatkan kamera.")

        problem = quality_problem(image_quality(crop))
        if problem is not None:
            raise NoFaceDetected(problem)

        tensor = torch.from_numpy(np.asarray(crop, dtype=np.float32)).permute(2, 0, 1)
        tensor = ((tensor - 127.5) / 128.0).unsqueeze(0)
        with torch.no_grad():
            vector = self._facenet(tensor)[0].numpy().astype(np.float64)
        norm = float(np.linalg.norm(vector))
        if not math.isfinite(norm) or norm == 0:
            raise NoFaceDetected("Embedding wajah tidak valid.")
        return (vector / norm).tolist()


def parse_device_embedding(raw: str) -> list[float]:
    """Embedding FaceNet yang dihitung aplikasi di HP (TFLite), dikirim sebagai larik JSON.

    Divalidasi ketat karena langsung disimpan sebagai identitas wajah: harus 512 angka terbatas
    (bukan bool) dengan norma mendekati 1 (model TFLite sudah menormalisasi L2). Norma di luar
    0,9-1,1 berarti aplikasi salah praproses, sehingga ditolak, bukan "diperbaiki" diam-diam.
    """
    import json

    if not isinstance(raw, str) or len(raw) > 64 * 1024:
        raise InvalidEmbedding("Embedding terlalu besar atau bukan teks.")
    try:
        values = json.loads(raw)
    except ValueError as exc:
        raise InvalidEmbedding("Embedding bukan JSON yang valid.") from exc
    if not isinstance(values, list) or len(values) != FACENET_EMBEDDING_DIM:
        raise InvalidEmbedding(f"Embedding harus berisi {FACENET_EMBEDDING_DIM} angka.")
    vector: list[float] = []
    for v in values:
        if isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v):
            raise InvalidEmbedding("Embedding berisi nilai yang tidak valid.")
        vector.append(float(v))
    norm = math.sqrt(sum(v * v for v in vector))
    if not 0.9 <= norm <= 1.1:
        raise InvalidEmbedding("Embedding belum dinormalisasi L2.")
    return [v / norm for v in vector]


def laplacian_variance(img) -> float:
    """Ukuran ketajaman gambar PIL: variansi filter Laplacian pada skala abu-abu."""
    import numpy as np

    g = np.asarray(img.convert("L"), dtype=np.float64)
    lap = g[:-2, 1:-1] + g[2:, 1:-1] + g[1:-1, :-2] + g[1:-1, 2:] - 4 * g[1:-1, 1:-1]
    return float(lap.var())


def build_embedder(kind: str) -> FaceEmbedder:
    kind = (kind or "mock").lower()
    if kind == "facenet":
        return FaceNetEmbedder()
    if kind == "mock":
        return MockFaceEmbedder()
    raise ValueError(f"FACE_EMBEDDER tidak dikenal: {kind!r} (pilih 'mock' atau 'facenet')")


class MockFaceEmbedder:
    model_version = "mock-v0"

    def embed(self, image: bytes) -> list[float]:
        if detect_image_type(image) is None or len(image) < 16:
            raise InvalidImage("Berkas bukan gambar yang valid.")

        seed = int.from_bytes(hashlib.sha256(image).digest(), "big")
        rng = random.Random(seed)
        vector = [rng.gauss(0.0, 1.0) for _ in range(EMBEDDING_DIM)]
        norm = math.sqrt(sum(v * v for v in vector))
        return [v / norm for v in vector]
