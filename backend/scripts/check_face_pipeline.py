"""Uji kesamaan pipeline notebook 00 (Bagian 3-4) dengan FaceNetEmbedder backend, plus ukur latensi.

Pemakaian:  python scripts/check_face_pipeline.py foto1.jpg [foto2.jpg ...]

Untuk tiap foto: embedding backend dibandingkan dengan embedding yang dibuat persis seperti
notebook (MTCNN extract_face margin 20 -> standardisasi -> FaceNet). Cosine harus >= 0,99.
Bila dua foto orang yang sama diberikan, skor mereka juga dicetak (bandingkan dengan threshold).
"""

import statistics
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import numpy as np  # noqa: E402
import torch  # noqa: E402
from facenet_pytorch import MTCNN, InceptionResnetV1, extract_face  # noqa: E402
from PIL import Image, ImageOps  # noqa: E402

from app.services.ml_service import FaceNetEmbedder, NoFaceDetected  # noqa: E402


def notebook_embedding(path: Path, mtcnn: MTCNN, net) -> np.ndarray | None:
    img = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
    boxes, probs = mtcnn.detect(img)
    if boxes is None:
        return None
    ok = [i for i, p in enumerate(probs) if p >= 0.90]
    if not ok:
        return None
    i = max(ok, key=lambda k: (boxes[k][2] - boxes[k][0]) * (boxes[k][3] - boxes[k][1]))
    face = extract_face(img, boxes[i], image_size=160, margin=20)
    x = ((face.float() - 127.5) / 128.0).unsqueeze(0)
    with torch.no_grad():
        v = net(x)[0].numpy().astype(np.float64)
    return v / np.linalg.norm(v)


def main(paths: list[str]) -> int:
    if not paths:
        print(__doc__)
        return 2
    emb = FaceNetEmbedder()
    mtcnn = MTCNN(image_size=160, margin=20, post_process=False, keep_all=True, device="cpu")
    net = InceptionResnetV1(pretrained="vggface2").eval()

    vectors, times, failed = {}, [], 0
    for p in map(Path, paths):
        t = time.perf_counter()
        try:
            mine = np.asarray(emb.embed(p.read_bytes()))
        except NoFaceDetected as exc:
            print(f"{p.name}: ditolak backend ({exc})")
            continue
        times.append(time.perf_counter() - t)
        ref = notebook_embedding(p, mtcnn, net)
        if ref is None:
            print(f"{p.name}: notebook tidak menemukan wajah")
            continue
        cos = float(mine @ ref)
        failed += cos < 0.99
        vectors[p.name] = mine
        print(f"{p.name}: cosine backend vs notebook = {cos:.5f} {'OK' if cos >= 0.99 else 'BEDA'}")

    names = list(vectors)
    for i in range(len(names)):
        for j in range(i + 1, len(names)):
            print(f"similarity {names[i]} <-> {names[j]}: {float(vectors[names[i]] @ vectors[names[j]]):.4f}")
    if times:
        print(f"latensi per foto (CPU): median {statistics.median(times)*1000:.0f} ms, "
              f"maks {max(times)*1000:.0f} ms")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
