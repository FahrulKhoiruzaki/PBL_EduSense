# Model wajah di perangkat (TFLite)

Letakkan di folder ini:

    facenet_vggface2_512.tflite

Berkas dibuat oleh **`ml/notebooks/00_FaceNet_Absensi_PBL.ipynb`, Bagian 10** (jalankan di Colab).
Notebook juga menghasilkan `facenet_vggface2_512.json` (metadata + hasil uji kesetaraan);
simpan di `ml/` sebagai catatan, tidak perlu di-bundle.

| | |
|---|---|
| Input | `float32 [1,160,160,3]`, RGB, piksel mentah 0-255 (praproses ada di dalam model) |
| Output | `float32 [1,512]`, sudah L2-normalisasi |
| `model_version` | `facenet-vggface2-512-v1` (sama dengan backend) |

**Tanpa berkas ini aplikasi tetap jalan:** foto dikirim ke server seperti biasa. Dengan berkas ini,
wajah diproses di HP dan hanya embedding (512 angka) yang dikirim; foto tidak keluar dari perangkat.

Ukuran: float16 sekitar 56 MB, float32 sekitar 112 MB. GitHub menolak berkas di atas 100 MB,
jadi pakai float16 (notebook mencobanya lebih dulu) bila model ikut di-commit.
