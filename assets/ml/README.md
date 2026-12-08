# Model Wajah di Perangkat (TFLite)

Folder ini berisi model FaceNet yang dipakai aplikasi untuk menghitung *embedding* wajah
langsung di HP. Selama berkasnya ada, foto siswa **tidak dikirim ke server** — hanya vektor
512 angka (`embedding`) dan `model_version` yang dikirim.

## Berkas

| | |
|---|---|
| Nama | `facenet_vggface2_512.tflite` |
| Ukuran | 47.546.352 byte (45,34 MiB) |
| SHA-256 | `1cc38f0a35fea8e195f654322d2ca3b4d5a496014afb78c71bb8b7394aa7f79f` |
| Format | TensorFlow Lite, skema versi 3 |

## Model

| | |
|---|---|
| Arsitektur | FaceNet `InceptionResnetV1`, bobot `vggface2` (pra-latih) |
| Keluaran | *Embedding* wajah 512 dimensi, sudah L2-normalisasi |
| `model_version` | `facenet-vggface2-512-v1` (sama dengan backend, sehingga embedding HP dan server sebanding) |
| Pelatihan | **Tidak ada pelatihan ulang/model baru.** Ini konversi dari bobot FaceNet yang sama. |

## Kontrak input/output (jangan diubah)

| | |
|---|---|
| Input | `float32 [1,160,160,3]`, NHWC, RGB, piksel mentah **0–255** |
| Praproses | `(x - 127.5) / 128` sudah **di dalam graf model** |
| Output | `float32 [1,512]`, sudah L2-normalisasi **di dalam graf** |
| Bentuk | statis, batch 1 (tidak ada `-1`) |
| Operator kustom | tidak ada (tanpa Flex/custom op) |

**Aturan di sisi aplikasi — jangan dilakukan:**
- jangan bagi dengan 255;
- jangan pakai mean/std ImageNet;
- jangan kirim `Uint8List` (harus `Float32List` nilai 0–255);
- jangan urutan BGR (harus RGB);
- jangan normalisasi ulang output (sudah L2 di dalam model). Kode saat ini tetap memanggil
  L2 sekali lagi hanya sebagai penjaga nilai NaN/norm nol; efeknya ~1e-7, tidak mengubah hasil.

Semua aturan ini sudah diterapkan di `lib/core/ml/` (lihat bagian berikut).

## Detail teknis berkas

Hasil pembacaan langsung isi `.tflite`:

- 1 *subgraph* bernama `main`, *graph* `serving_default`.
- 595 tensor, 324 operator.
- 13 jenis operator standar TFLite: `CONV_2D`, `FULLY_CONNECTED`, `MAX_POOL_2D`,
  `CONCATENATION`, `ADD`, `MUL`, `SUM`, `SQRT`, `MAXIMUM`, `POW`, `SQUEEZE`, `TANH`,
  dan `DEQUANTIZE`. **Tidak ada operator kustom/Flex.**
- Komposisi tipe tensor: 133 tensor `float16` (bobot, didekuantisasi otomatis saat
  inferensi), 460 tensor `float32` (aktivasi, bias, input/output), 2 tensor `int32`.
- Nama tensor: input `serving_default_args_0`, output `serving_default_output_0_output`.

## Cara aplikasi memuatnya

- Pustaka: `tflite_flutter` 0.12.1.
- `Interpreter.fromAsset('assets/ml/facenet_vggface2_512.tflite', threads: 2)`.
  Implementasinya `rootBundle.load` → `fromBuffer`, jadi model **tidak perlu** disimpan
  tanpa kompresi khusus (`noCompress`) dan tidak memakai `openFd`.
- Saat dimuat, bentuk model divalidasi: harus `[1,160,160,3]` dan `[1,512]`.
  Kalau tidak cocok, aplikasi menolak model dan kembali ke jalur server.
- Konstanta ada di `lib/core/ml/face_embedder.dart`; pipeline di
  `lib/core/ml/face_embedder_device.dart`.

## Alur pemrosesan di HP

```
foto kamera
  -> ML Kit cari wajah terbesar (google_mlkit_face_detection)
  -> crop dengan margin 20 px
  -> resize 160x160
  -> gerbang kualitas: sisi wajah >= 60 px, ketajaman (Laplacian) >= 15
  -> FaceNet TFLite -> vektor 512-d
  -> kirim embedding + model_version ke server
```

Foto asli tidak ikut dikirim.

## Bila berkas ini tidak ada

Aplikasi **tetap berjalan**: foto dikirim ke server seperti jalur lama dan server yang
menghitung embedding. Kondisi yang memakai jalur server: berkas tidak ada, aplikasi di
web, atau di desktop.

## Dampak ukuran

Model menambah **+47,55 MB** ke APK dan disimpan tidak terkompresi (isinya sudah padat).
Untuk rilis, kecilkan dengan `flutter build apk --split-per-abi` atau App Bundle, bukan
dengan mengompres ulang berkas.

## Batasan

1. **Bukan angka akurasi absensi.** Evaluasi model memakai dataset wajah selebriti, bukan
   siswa SD (hijab, kacamata, cahaya kelas, kamera HP belum terwakili).
2. **Detektor HP berbeda dari backend.** Di HP memakai ML Kit, bukan MTCNN, sehingga crop
   dan skor bisa bergeser. Ambang cosine default backend `0.7145` (hasil validasi notebook)
   hanya titik awal untuk jalur HP. Nilai efektif dibaca dari `FACE_MATCH_THRESHOLD` di
   `backend/.env`; konfigurasi lokal saat ini memakai `0.8` (lebih ketat), jadi kalibrasi
   ulang dengan foto siswa nyata bila wajah asli sering ditolak.
3. **Tanpa anti-spoofing.** Foto cetak/layar HP bisa dikenali. Mitigasi: guru mengawasi
   saat pemindaian.
4. Kalibrasi dengan foto siswa nyata sangat disarankan sebelum dipakai untuk absensi resmi.

## Mengganti model

Pertahankan kontrak input/output di atas. Jika bobot atau praproses berubah, ubah juga
`modelVersion` (`faceModelVersion` di `lib/core/ml/face_embedder.dart`). Embedding hanya
sebanding dengan yang `model_version`-nya sama; setelah berganti model, wajah siswa perlu
didaftarkan ulang.

> Catatan: berkas ini ikut ter-bundle ke APK karena seluruh folder `assets/ml/`
> didaftarkan di `pubspec.yaml`. Ukurannya kecil (sekitar 5 KB), jadi tidak masalah.
