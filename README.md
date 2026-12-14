# PBL_EduSense

EduSense — sistem informasi sekolah SDN 02 Pakunden (Flutter + FastAPI).

## Menjalankan proyek (langkah lengkap)

Perintah di bawah untuk **Windows (PowerShell)**. Buka **dua terminal**: satu untuk backend, satu untuk Flutter.

### Prasyarat
- [Git](https://git-scm.com), [Flutter](https://docs.flutter.dev/get-started/install) (cek: `flutter doctor`), **Python 3.11+**
- **PostgreSQL 13+** yang sedang berjalan, dan password user `postgres` diketahui
- Untuk HP Android: aktifkan **Developer Mode** Windows (Settings > System > For developers), kalau tidak `flutter run` gagal dengan "symlink support"

### 1. Ambil kode
```powershell
git clone https://github.com/FahrulKhoiruzaki/PBL_EduSense.git
cd PBL_EduSense
git checkout develop        
```

### 2. Backend (sekali saja)
```powershell
cd backend
python -m venv .venv
.venv\Scripts\python.exe -m pip install -r requirements.txt -r requirements-dev.txt
copy .env.example .env
```

Buka `backend\.env` dan isi:

| Variabel | Isi |
|---|---|
| `DATABASE_URL` | `postgresql+psycopg://postgres:PASSWORD_POSTGRES_ANDA@localhost:5432/edusense_dev` |
| `SECRET_KEY` | string acak **minimal 32 karakter**. Buat dengan `.venv\Scripts\python.exe -c "import secrets;print(secrets.token_hex(32))"` |
| `CORS_ORIGINS` | `http://localhost:8080` (wajib bila Flutter dijalankan di browser) |

> `.env.example` sudah menyetel `FACE_EMBEDDER=facenet` (pengenalan wajah asli). Pasang paket ML
> seperti di [Absensi wajah](#absensi-wajah), atau ubah ke `FACE_EMBEDDER=mock` bila hanya ingin
> mencoba alur aplikasi tanpa model.

Buat database dan isi data awal:
```powershell
createdb -U postgres edusense_dev
.venv\Scripts\python.exe -m scripts.init_db     # membuat tabel + semua migrasi
.venv\Scripts\python.exe -m scripts.seed        # data demo
```
Bila `createdb` tidak dikenali, buat database `edusense_dev` lewat pgAdmin.

**Data siswa tim (opsional, supaya sama dengan data pengembang).** `seed` membuat siswa demo. Untuk
memakai data yang sama dengan tim (Alfan, Yanuar, faiq nabil, fahrul di kelas 5A, lengkap dengan akun
orang tua), jalankan setelah `seed`:
```powershell
.venv\Scripts\python.exe -m scripts.seed_tim --hapus-demo
```
Perintah ini **menghapus semua siswa demo** (beserta absensi dan nilainya), lalu menambahkan siswa tim.
Tanpa `--hapus-demo`, siswa tim hanya ditambahkan. Data wajah tidak ikut repo; daftarkan wajah lewat
aplikasi (wali kelas `rina@sdn02.test`). Akun guru dan admin demo tetap ada.

> `init_db` aman diulang. **Jalankan lagi setiap kali `git pull` membawa migrasi baru** di
> `backend/db/migrations/` (kalau terlewat, fitur terkait error, mis. Jadwal Pelajaran).

### 3. Jalankan backend (terminal 1)
```powershell
cd backend
.venv\Scripts\python.exe -m uvicorn app.main:create_app --factory --reload --port 8081 --host 0.0.0.0
```
Berhasil bila muncul `Application startup complete`. Cek di browser: `http://localhost:8081/health`.

> Pakai `.venv\Scripts\python.exe -m uvicorn ...` seperti di atas, **bukan** `uvicorn` langsung.
> Perintahnya tidak bergantung pada `activate`, sehingga tetap jalan walau folder venv dipindah.
> Jangan menambahkan titik di akhir perintah (`0.0.0.0.` menyebabkan `getaddrinfo failed`).

### 4. Jalankan Flutter (terminal 2)
Dari folder root proyek:
```powershell
flutter pub get
```

**Di browser:**
```powershell
flutter run -d web-server --web-port 8080 --dart-define=API_BASE_URL=http://localhost:8081/api/v1
```
Lalu buka `http://localhost:8080`. Tekan `R` di terminal untuk memuat ulang setelah ubah kode.

**Di HP Android** (HP dan laptop harus satu Wi-Fi):
```powershell
ipconfig                                  # catat IPv4 Wi-Fi laptop, mis. 192.168.1.20
flutter devices                           # catat id HP
flutter run -d <id_hp> --dart-define=API_BASE_URL=http://192.168.1.20:8081/api/v1
```
Bila IP laptop berubah (pindah Wi-Fi), pakai IP baru. Kamera di browser butuh `localhost` atau HTTPS.

### 5. Akun demo
Password semua akun seeder: `Password123`.

| Peran | Email |
|---|---|
| Admin | `admin@sdn02.test` |
| Guru (wali 5A + mapel 5B) | `rina@sdn02.test` |
| Guru (mapel 5A dan 5B) | `andi@sdn02.test` |
| Orang tua | `ortu.wijaya@sdn02.test` |

Daftar lengkap ada di [`backend/README.md`](backend/README.md).

### Absensi wajah
- `.env.example` sudah menyetel `FACE_EMBEDDER=facenet` (FaceNet asli). Bila hanya ingin mencoba
  alur aplikasi tanpa model, ubah menjadi `FACE_EMBEDDER=mock` — nilai itu hanya placeholder,
  **bukan** pengenalan wajah sungguhan.
- Paket ML untuk `facenet`:
  ```powershell
  .venv\Scripts\python.exe -m pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu
  .venv\Scripts\python.exe -m pip install -r requirements-ml.txt
  .venv\Scripts\python.exe -m pip install --no-deps facenet-pytorch
  ```
  Unduhan torch cukup besar dan bobot model diunduh saat pemakaian pertama.
- Ambang pengenalan dapat diatur di `backend\.env`: `FACE_MATCH_THRESHOLD=0.7145` (cosine minimum),
  `FACE_MIN_MARGIN=0.05` (selisih minimum dengan siswa terbaik kedua), dan
  `FACE_MAX_PHOTOS_PER_STUDENT=5` (maksimum embedding per siswa).
- **Data wajah tidak ikut repo.** Siswa demo belum punya wajah: daftarkan lewat aplikasi (wali kelas)
  sebelum memindai. Pakai 5 foto yang terang, tajam, dan menghadap lurus; foto buruk membuat siswa
  salah dikenali sebagai orang lain. Pendaftaran baru **menambah** vektor (maks. 5 per siswa);
  tombol **Hapus Pendaftaran Wajah** menghapus semuanya, jadi daftar ulang setelahnya hanya
  menyimpan vektor terbaru.
- Model TFLite di HP sudah ada di repo (`assets/ml/facenet_vggface2_512.tflite`, ±47 MB): aplikasi
  Android/iOS menghitung embedding di perangkat dan hanya mengirim vektor. Di web, desktop, atau bila
  berkas model tidak tersedia, aplikasi mengirim foto dan server yang menghitung. Lihat
  [`assets/ml/README.md`](assets/ml/README.md).
- Alur absensi sengaja dibuat cepat: cukup wajah masuk area panduan dan lolos gerbang kualitas foto,
  satu frame bagus langsung dikirim (tanpa menunggu frame stabil kedua). Pemeriksaan lima pose
  (lurus, kiri, kanan, bawah, atas) hanya ada di pendaftaran wajah portal wali kelas. Tantangan
  gerakan untuk absensi (`enableLiveness`) tersedia tetapi bawaannya mati; nyalakan bila suatu saat
  perlu menolak foto/dokumen statis.
- Admin dapat mengatur **Jam mulai absen** dan **Batas jam terlambat** di menu Pengaturan (ikon gerigi).
  Sebelum jam mulai, pindai wajah dan absen manual ditolak.
- Rekap absensi satu kelas bisa diunduh sebagai Excel (`.xlsx`) lewat tombol **Unduh Rekap Excel** di
  layar rekap absensi portal guru. Tombol itu membuka tiga pilihan isi berkas:
  1. **Rekap kehadiran** — status absensi satu tanggal (tanggal yang sedang dipilih di layar), semua
     siswa kelas ikut tercantum, termasuk yang belum diabsen.
  2. **Rekap akurasi** — semua baris `scan_log.csv` milik kelas ini dari seluruh tanggal, tanpa
     hitungan metrik. Tidak terpengaruh filter tanggal.
  3. **Keduanya** — lembar kehadiran dan lembar log pemindaian dalam satu berkas.
  Nama berkas: `rekap_absensi_<kelas>_<tanggal>.xlsx`, `rekap_akurasi_...`, `rekap_lengkap_...`.
- Setiap pemindaian wajah dicatat ke `backend/uploads/scan_log.csv` (waktu, hasil, nama, skor, sumber,
  dan kolom `uji` yang masih kosong). Metrik akurasi dihitung dari baris berlabel `uji` (nama siswa
  asli untuk genuine atau `impostor`) lewat skrip, bukan dari lembar Excel. Jalankan dari folder
  `backend`:
  ```powershell
  .venv\Scripts\python.exe -m scripts.scan_metrics
  .venv\Scripts\python.exe -m scripts.calibrate_threshold
  ```
  Skrip pertama menghitung TP/TN/FP/FN, akurasi, FAR, dan FRR; skrip kedua menyarankan ambang batas
  per `sumber` (embedding HP vs foto server) dari log yang sama.

### Masalah umum
| Gejala | Penyebab / solusi |
|---|---|
| Login: "Tidak dapat terhubung ke server" | Backend belum jalan, atau `API_BASE_URL` salah, atau port browser belum ada di `CORS_ORIGINS` |
| `'uvicorn' is not recognized` | Pakai `.venv\Scripts\python.exe -m uvicorn ...` |
| `ModuleNotFoundError` saat start backend | `.venv\Scripts\python.exe -m pip install -r requirements.txt` |
| Menu/fitur error setelah `git pull` | Jalankan lagi `python -m scripts.init_db` |
| `Building with plugins requires symlink support` | Aktifkan Developer Mode Windows |
| Build Android gagal "AGP" | Perbarui Android Studio / SDK; proyek memakai AGP 9.1.1 |
| HP tidak bisa login | HP dan laptop beda Wi-Fi, atau firewall menutup port 8081 |

## Build & Deploy PWA (Orang Tua dan Admin)

Portal Orang Tua dan Panel Admin berjalan pada entrypoint web (`lib/main_website.dart`) dan dapat
di-install sebagai PWA (Progressive Web App) di perangkat mobile maupun desktop.

### Build

```bash
# build PWA/website (Orang Tua + Admin + Website Sekolah)
flutter build web -t lib/main_website.dart --dart-define=API_BASE_URL=https://<host-backend>/api/v1

# bila dideploy di subpath (mis. https://contoh.id/edu/), tambahkan:
#   --base-href /edu/
```

Hasil build ada di `build/web`. File penting yang dihasilkan/dipakai:

- `manifest.json` — identitas PWA: nama "EduSense · SDN 02 Pakunden", short name "EduSense",
  `theme_color` `#80678C` (warna primer aplikasi), `background_color` `#FFFDFB`, `display:
  standalone`, ikon 192/512 (termasuk varian maskable).
- `flutter_service_worker.js` — service worker yang dihasilkan otomatis oleh Flutter. Ia hanya
  melakukan **pre-caching aset statis aplikasi** (file build). Ia **tidak** menyimpan respons API,
  token autentikasi, maupun data nilai siswa ke cache, dan tidak mengklaim dukungan offline penuh —
  fitur yang butuh data tetap memerlukan koneksi ke backend.

### Deploy

1. Serve folder `build/web` dari host HTTPS (service worker dan prompt install hanya aktif di atas
   HTTPS, atau `localhost` saat pengembangan).
2. Pastikan `API_BASE_URL` pada build menunjuk ke backend FastAPI yang dapat dijangkau browser
   (perhatikan CORS di backend).
3. Prompt install muncul otomatis dari browser (Chrome/Edge: ikon install di address bar; Safari
   iOS: *Add to Home Screen*) hanya bila browser mendukung — aplikasi tidak memasang tombol
   install buatan sendiri.
4. Akses berbasis peran tetap berlaku di dalam PWA: Orang Tua hanya melihat data anaknya sendiri,
   Admin memiliki akses penuh — dijamin oleh routing login/role di `WebShell`, bukan oleh PWA.

### Catatan keamanan cache

Service worker Flutter hanya mencache aset statis yang dihasilkan `flutter build web`. Seluruh
data dinamis (nilai, kehadiran, profil) diambil langsung lewat request API dengan header
`Authorization` dan tidak pernah disimpan ke Cache Storage yang dibaca lintas pengguna.
