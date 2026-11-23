# Model Card: Pengenalan Wajah EduSense

## Ringkasan
| | |
|---|---|
| Tujuan | Mencatat kehadiran siswa dari foto wajah (guru memindai, siswa dicocokkan dengan wajah terdaftar) |
| Model | MTCNN (deteksi) + FaceNet `InceptionResnetV1` bobot `vggface2` (embedding 512-d, L2) |
| `model_version` di DB | `facenet-vggface2-512-v1` |
| Pencocokan | Cosine similarity ke foto terdaftar; skor siswa = foto terbaik; terima bila skor >= `FACE_MATCH_THRESHOLD` **dan** unggul >= `FACE_MIN_MARGIN` atas siswa lain |
| Kode | `backend/app/services/ml_service.py`, `backend/app/services/face_service.py` |
| Notebook | `ml/notebooks/01`-`06` (dijalankan berurutan di Google Colab, data di Drive `PBL_FaceNet`) |

SVM (notebook 04) **hanya baseline pembanding**. Backend tidak memakai SVM, karena SVM *closed-set* (tidak bisa
menolak orang tak dikenal dan harus dilatih ulang tiap ada siswa baru).

## Data pelatihan/evaluasi
Pins Face Recognition (Kaggle, `hereisburak/pins-face-recognition`): 105 identitas selebriti, 17.534 gambar.
MTCNN berhasil pada 17.485 (49 gagal). Split per gambar: train 12.193 / validation 2.621 / test 2.671.

## Hasil (dataset Pins, bukan siswa)
| Evaluasi | Hasil |
|---|---|
| SVM, test, closed-set | akurasi 99,44%, macro F1 99,46% |
| Pemisahan embedding (validation) | similarity orang sama 0,652 +/- 0,135; berbeda 0,045 +/- 0,157 |
| Cosine, gallery penuh, threshold 0,7145 (validation) | AUC 0,988; balanced acc. 95,8% |
| Cosine, test | diterima 95,1%; akurasi pada yang diterima 99,8%; keseluruhan 95,0% |
| Open-set, 1/3/5 foto per siswa | **jalankan notebook 06** lalu salin ringkasannya ke sini |

## Konfigurasi backend
```
FACE_EMBEDDER=facenet
FACE_MATCH_THRESHOLD=0.7145   # dari notebook 05; ganti dengan rekomendasi notebook 06 (k=5) bila berbeda
FACE_MIN_MARGIN=0.05
FACE_MAX_PHOTOS_PER_STUDENT=5
```
Gerbang kualitas di backend (foto ditolak sebagai "wajah tidak terdeteksi"): probabilitas wajah < 0,90, sisi wajah
< 60 px, atau terlalu buram (variansi Laplacian < 15). Bila di lapangan terlalu banyak foto bagus ditolak,
turunkan `FaceNetEmbedder.MIN_SHARPNESS` / `MIN_FACE_PX`.

## Keterbatasan (jujur)
1. **Domain berbeda.** Data selebriti dewasa, foto berkualitas media. Belum ada anak SD, hijab, kacamata, cahaya
   kelas, atau kamera HP. Angka di atas **bukan** akurasi absensi.
2. **Kemungkinan overlap pra-latih.** Bobot vggface2 dilatih pada data wajah publik yang bisa memuat selebriti yang
   sama, jadi angka dataset ini cenderung optimistis.
3. **Split per gambar**, bukan per sesi: foto yang hampir sama dari satu orang bisa tersebar di train dan test.
4. **Tanpa anti-spoofing.** Foto cetak atau layar HP dapat dikenali sebagai siswa. Mitigasi operasional: guru
   mengawasi pemindaian; jangan dipakai untuk keputusan bernilai tinggi.
5. **Bias demografis** FaceNet/vggface2 belum diukur pada populasi sekolah.
6. Dataset hanya berisi identitas yang dikenal; kemampuan menolak orang asing baru diperkirakan di notebook 06
   (simulasi) dan harus dikonfirmasi dengan data nyata.

## Validasi wajib sebelum dipakai (data siswa)
Lakukan dengan persetujuan sekolah dan orang tua/wali; simpan foto uji terpisah dari foto pendaftaran.
1. Pilih 20-30 siswa; daftarkan 3-5 foto tiap siswa lewat aplikasi.
2. Ambil >= 5 foto uji per siswa di kondisi nyata (pagi/siang, di kelas, kamera yang akan dipakai).
3. Ambil foto >= 10 orang tidak terdaftar (guru/siswa lain kelas) sebagai uji penolakan.
4. Hitung: tingkat siswa dikenali benar, salah-identitas, dan orang asing diterima (FAR). Target awal yang
   disarankan: salah-identitas <= 0,5% dan FAR <= 1%. Sesuaikan `FACE_MATCH_THRESHOLD` dari data ini.
5. Ukur kecocokan pipeline dan latensi: `python backend/scripts/check_face_pipeline.py foto1.jpg foto2.jpg ...`
   (cosine backend vs notebook harus >= 0,99; catat latensi CPU).

## Menggantikan model
Ubah `FaceNetEmbedder.model_version` bila preprocessing atau bobot berubah. Embedding hanya dibandingkan dengan
`model_version` yang sama, jadi wajah harus didaftarkan ulang.

## Reproduksibilitas
Seed 42 untuk notebook 06. Notebook 01 melakukan split sendiri; catat seed-nya bila diubah. Versi paket: lihat
`backend/requirements-ml.txt` dan `backend/requirements.lock`; Colab memakai `pip install --no-deps facenet-pytorch`.
