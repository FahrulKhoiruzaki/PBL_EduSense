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
from typing import Protocol

EMBEDDING_DIM = 128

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


class FaceNetEmbedder:
    """FaceNet (InceptionResnetV1, bobot vggface2) + MTCNN, sama dengan notebook 00 (Bagian 3 dan 4).

    Pipeline: MTCNN (margin 20 proporsional, probabilitas wajah >= 0,90, wajah terbesar) -> crop
    RGB 160x160 dengan margin relatif seperti `extract_face` -> standardisasi
    (x - 127.5) / 128 -> embedding 512-d yang dinormalisasi L2.
    Butuh `torch`, `torchvision`, `facenet-pytorch` (lihat requirements-ml.txt); model dimuat
    saat pemakaian pertama agar server tanpa fitur wajah tetap cepat menyala.
    """

    model_version = FACENET_MODEL_VERSION
    IMAGE_SIZE = 160
    MARGIN = 20
    MIN_FACE_PROB = 0.90
    MAX_IMAGE_SIDE = 1600
    # Gerbang kualitas: wajah terlalu kecil atau buram menghasilkan embedding yang tidak andal.
    MIN_FACE_PX = 60
    MIN_SHARPNESS = 15.0  # variansi Laplacian pada crop 160x160 skala abu-abu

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
            boxes, probs = self._mtcnn.detect(img)
        if boxes is None or probs is None:
            raise NoFaceDetected("Tidak ada wajah pada gambar.")

        boxes = np.asarray(boxes, dtype=np.float64)
        probs = np.asarray(probs, dtype=np.float64)
        ok = np.isfinite(boxes).all(axis=1) & np.isfinite(probs) & (probs >= self.MIN_FACE_PROB)
        if not ok.any():
            raise NoFaceDetected("Tidak ada wajah yang cukup jelas pada gambar.")
        boxes = boxes[ok]
        areas = (boxes[:, 2] - boxes[:, 0]) * (boxes[:, 3] - boxes[:, 1])
        x1, y1, x2, y2 = boxes[int(np.argmax(areas))]
        if min(x2 - x1, y2 - y1) < self.MIN_FACE_PX:
            raise NoFaceDetected("Wajah terlalu kecil. Dekatkan kamera.")

        # Margin proporsional terhadap ukuran wajah, lalu 160x160
        # (sama dengan extract_face di notebook 00, Bagian 3).
        crop = img.crop(
            crop_face_box(
                float(x1),
                float(y1),
                float(x2),
                float(y2),
                img.width,
                img.height,
                image_size=self.IMAGE_SIZE,
                margin=self.MARGIN,
            )
        ).resize((self.IMAGE_SIZE, self.IMAGE_SIZE), Image.Resampling.BILINEAR)

        if laplacian_variance(crop) < self.MIN_SHARPNESS:
            raise NoFaceDetected("Foto terlalu buram. Ulangi pengambilan foto.")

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
