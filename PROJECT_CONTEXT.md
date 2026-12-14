# PROJECT_CONTEXT.md — Portal Guru (Portal Guru Mata Pelajaran)

Dokumen konteks pengembangan proyek EduSense / PBL_EduSense. Gunakan sebagai pedoman AI Agent.

Aturan Git dan alur kerja (satu tugas satu commit, tidak commit langsung ke `develop`/`main`, dilarang reset/clean/force-push tanpa konfirmasi, dilarang commit `.env`, `.pgpass`, `.pgdata/`, `build/`, `.dart_tool/`, `uploads/`) sudah ada di [AGENTS.md](AGENTS.md) dan **memiliki prioritas tertinggi**. Dokumen ini melengkapi, tidak menggantikan, aturan tersebut.

Panduan penggunaan untuk sesi berikutnya:

1. Baca `AGENTS.md` jika tersedia.
2. Baca `PROJECT_CONTEXT.md`.
3. Periksa status Git (`git status`).
4. Pahami halaman yang sedang dikerjakan.
5. Ikuti batasan UI/UX.
6. Jangan mengubah backend.
7. Kerjakan satu halaman dalam satu tahap.

---

## 1. Identitas dan tujuan proyek

- Nama aplikasi: **EduSense** (sistem informasi sekolah SDN 02 Pakunden).
- Modul yang sedang dikerjakan: **Portal Guru Mata Pelajaran** (Aplikasi Guru untuk Guru Mapel).
- Tujuan utama: meningkatkan kualitas UI/UX agar aplikasi lebih rapi, modern, mudah dipahami, dan cepat digunakan oleh guru.
- Perubahan yang diinginkan hanya pada UI/UX (lihat bagian 6). Seluruh fungsi, perilaku, backend, database, dan API yang sudah berjalan harus dipertahankan.

## 2. Framework dan teknologi

- Frontend: **Flutter** (Dart SDK `^3.13.2`), Material 3, `google_fonts` (Inter), Riverpod, Dio, camera, image_picker, tflite_flutter, google_mlkit_face_detection, shared_preferences, url_launcher, share_plus, file_picker, path_provider, image.
- Backend: **Python 3.11+ / FastAPI (Starlette)** + PostgreSQL.
- Tidak ada GoRouter. Navigasi manual dengan `Navigator` / `MaterialPageRoute`, tab utama memakai `GlobalKey<NavigatorState>` + `IndexedStack`.
- Aplikasi memiliki beberapa entrypoint: `lib/main.dart` (aplikasi guru/native), `lib/main_website.dart` (PWA: Orang Tua + Admin + Website Sekolah).

## 3. Struktur direktori

Struktur singkat (per inspeksi):

- Root: `lib/`, `test/`, `assets/`, `backend/`, `android/`, `ios/`, `web/`, `windows/`, `linux/`, `macos/`, `build/`, plus konfigurasi (`pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.gitignore`, `.metadata`).
- `lib/`:
  - `main.dart`, `main_website.dart`
  - `core/` — tema, jaringan API (`core/network/`), kamera, formatters, ML wajah (`core/ml/`), dll.
  - `models/` — model data Dart.
  - `providers/` — state management Riverpod.
  - `repositories/` — akses ke API.
  - `widgets/` — komponen bersama (card, grid, toast, tabel, chart, form, dll.).
  - `features/` — `guru/`, `admin/`, `orang_tua/`, `web_auth/`, `website/`.
- `backend/` — aplikasi FastAPI (`app/`), skema/migrations (`db/`), script inisialisasi (`scripts/`), test.

## 4. Navigasi utama

Tab utama untuk sesi Guru Mapel (role `guruMapel`), dari `lib/features/guru/screens/main_layout.dart`:

| # | Label | Root screen | Ikon yang dipakai di kode |
|---|---|---|---|
| 1 | Home | `HomeScreen` | `Icons.home_outlined` / `Icons.home` |
| 2 | Jadwal | `LessonScheduleScreen` | `Icons.calendar_month_outlined` / `Icons.calendar_month_rounded` |
| 3 | Absen | `AttendancePickerScreen` | `Icons.fact_check_outlined` / `Icons.fact_check_rounded` |
| 4 | Kelas | `ClassScreen` | `Icons.grid_view_outlined` / `Icons.grid_view_rounded` |

Spesifikasi yang Anda berikan meminta: Home (house), Jadwal (calendar-days), Absen (clipboard-check), Kelas (grid-2x2). **Perbedaan**: kode memakai home, calendar_month, fact_check, grid_view; dan untuk role wali tab menjadi 3 (Home, Hadir, Kelas; "Absen" diganti label "Hadir" dengan ikon `Icons.radio_button_checked`, dan "Jadwal" dihilangkan). Ini perlu keputusan eksplisit sebelum diubah.

Navigasi antar-halaman (bukan tab): `pushPage()` / `openTarget()` di `lib/features/guru/navigation/app_router.dart` (pakai `MaterialPageRoute`), dengan rute `AppRoute` (`attendanceClass`, `gradeDetail`, `needAttention`, `stats`, `grades`) dan `NavTarget` untuk target arah.

Indikator menu aktif: guruMapel memakai `NavigationBar` (selected → warna `c.primary`, indicator `c.primarySoft`, bentuk rounded); wali memakai `BottomNavigationBar` (`type: fixed`). `goTab()` mengganti tab dan (default) membersihkan stack tab.

## 5. Identitas visual

- Identitas yang dipakai untuk sesi Guru Mapel: **Modern Dark Purple** — background gelap, aksen ungu muda.
- Palet `AppColors.guruMapelDark` (`lib/core/theme.dart`): bg `#0B0611`, page bg `#12091B`, surface kartu `#1E1229`, primary `#9638F5`, accent `#C66BFF`, primarySoft `#3B1D54`; kontras teks baik.
- Tema dasar lain (light/dark) memakai nama "Soft Elegant Education" (Warm Ivory & Charcoal) — berbeda dari identitas Modern Dark Purple dan dipakai untuk mode non-guruMapel / system theme.
- Token desain (`lib/features/guru/theme/guru_design_tokens.dart`): `pagePadding=16`, `sectionSpacing=18`, `cardPadding=16`, `cardRadius=18` (sudut membulat), `navigationHeight=68`, `navigationIndicatorRadius=16`.
- Material 3; typography Inter via `AppTheme` dan extension `context.colors` / style helpers (`context.styleH1`, `styleH2`, dst.).
- Target mobile-first: untuk sesi guruMapel, `main.dart` membatasi content ke `maxWidth: 430` (kecuali admin web full bleed).

## 6. Batasan perubahan UI/UX

Yang **diperboleh** (hanya):
- UI, UX, layout, warna, typography, spacing.
- Komponen visual, ikon.
- Navigasi tampilan.
- Penambahan halaman frontend yang belum tersedia.
- Perbaikan responsivitas.

Larangan mutlak (jangan dilakukan):
- Mengubah backend.
- Mengubah database, struktur tabel, relasi database.
- Mengubah API endpoint.
- Mengubah autentikasi, otorisasi, middleware.
- Mengubah logika bisnis.
- Mengubah mekanisme penyimpanan.
- Mengubah fungsi aplikasi yang sudah berjalan.
- Menghapus/rebuat aplikasi dari awal, mengganti arsitektur proyek, atau melakukan refactoring besar yang tidak diperlukan.

## 7. Larangan mengubah backend

Tidak boleh diubah/dimodifikasi: file Python di `backend/` (routers, schemas, service, db/migrations), skema tabel, relasi, endpoint apa pun, autentikasi/otorisasi, middleware, logika bisnis, mekanisme penyimpanan, serta file konfigurasi backend. Seluruh hal di atas hanya boleh dibaca untuk memahami integrasi.

## 8. Daftar halaman Portal Guru Mapel

Entry utama (tab): Home (`HomeScreen`), Jadwal (`LessonScheduleScreen`), Absen (`AttendancePickerScreen`), Kelas (`ClassScreen`).

Sub-halaman (via `pushPage`/`openTarget`):

- Home: aksi cepat, aktivitas terbaru, perkembangan kelas, info yang perlu perhatian.
- Jadwal: jadwal mengajar (per kelas/ periode).
- Absen: pemilihan kelas (`AttendancePickerScreen`) → daftar siswa & input manual + face recognition (`AttendanceClassScreen`) → rekap absensi (`AttendanceRecapScreen`); face enrollment (`FaceEnrollmentScreen`).
- Kelas (guruMapel) menu: **Nilai** (`GradesScreen`, `GradeDetailScreen`, `SubjectRecapScreen`, `BatchGradesScreen`), **Statistik Pembelajaran** (`ClassStatisticsScreen`), **Ringkapan Kelas** (`ClassSummaryScreen`), **Daftar Siswa** (`StudentsScreen`, `StudentDetailScreen`).
- Riwayat: `HistoryScreen` ("Riwayat Kelas" / "Riwayat Perkembangan").
- Butuh perhatian: `NeedAttentionScreen` (Belum hadir / Nilai turun / Pendampingan).
- Untuk wali, menu Kelas berbeda: Nilai, **Rekap Semua Mapel** (`ClassReportScreen`), Statistik Kelas (`StatsScreen`), Now Brief (`NowBriefScreen`), Siswa.
- Profil (dari tab/penggunaan lain): `ProfileScreen`, notifikasi, login, dll.

## 9. Status pengerjaan setiap halaman

Kategori: **Selesai** (implementasi + integrasi backend sudah ada), **Perlu verifikasi** (butuh cek visual/test), atau **Belum tersedia**.

- Home — Selesai (dashboard: aksi cepat, aktivitas terbaru, perkembangan kelas, info perhatian; quick link ke Nilai, Statistik Pembelajaran (guruMapel), Ringkapan Kelas, Daftar Siswa).
- Jadwal — Selesai (jadwal mengajar; integritas backend `/lesson-schedule/...`).
- Absen (pemilihan kelas) — Selesai.
- Absen (daftar siswa + input manual) — Selesai; input manual dengan status **Hadir, Terlambat, Izin, Sakit, Alpa**; tombol simpan (`Simpan Absensi`); mekanisme penyimpanan absensi memakai endpoint backend yang ada.
- Absen (face recognition) — Selesai (kamera + izin kamera + deteksi wajah; akses kamera harus mengizinkan); enroll wajah ada (`FaceEnrollmentScreen`).
- Rekap Absensi — Selesai (dengan filter periode; "Lihat Rekap Absensi").
- Kelas menu (guruMapel) — Selesai: Nilai, Statistik Pembelajaran, Ringkapan Kelas, Daftar Siswa.
- Nilai (list, detail, tambah/edit/hapus, batch import, import Excel) — Selesai.
- Statistik Pembelajaran — Selesai (distribusi nilai, perkembangan nilai, ketuntasan, evaluasi, siswa peringkat/performa, perlu pendampingan); data scoped ke kelas yang diampu guru.
- Ringkapan Kelas — Selesai (jumlah siswa, ringkasan kehadiran, rata-rata nilai, ketuntasan belajar, perkembangan siswa, info perhatian, akses cepat).
- Daftar Siswa + detail siswa — Selesai.
- Riwayat — ada (Riwayat Kelas / Riwayat Perkembangan).
- Butuh perhatian — ada (Belum hadir, Nilai turun, Pendampingan).
- Halaman wali (Hadir, Statistik Kelas, Now Brief, Rekap Semua Mapel) — ada, namun tidak sesuai kontrak guruMapel; perlu keputusan.

**Tidak ditemukan** teks `TODO`/`Coming soon` di `lib/`. Namun beberapa halaman masih perlu verifikasi visual dan test (lihat bagian 10).

## 10. Halaman yang belum selesai / perbedaan yang perlu keputusan

- **Navigasi utama**: label/ikon belum sesuai spesifikasi (house/calendar-days/clipboard-check/grid-2x2); varian wali memakai 3 tab (Home, Hadir, Kelas) tanpa "Jadwal", dan "Absen" diganti "Hadir".
- **Rekap Semua Mapel** (`ClassReportScreen`): untuk guruMapel sudah tidak ada di menu Kelas (sesuai "hilangkan dari portal Guru Mapel"); untuk wali masih ada di menu wali. Keputusan: tetap boleh untuk wali?
- **Identitas visual**: tema default (light/dark "Soft Elegant Education") berbeda dari identitas Modern Dark Purple; hanya sesi guruMapel memakai tema dark purple.
- **Verifikasi visual/test** dari hasil audit TASK 2 untuk semua halaman guruMapel.

## 11. Keputusan desain yang sudah disepakati

1. Navigasi utama terdiri dari empat menu: Home, Jadwal, Absen, Kelas — dengan urutan tetap; nama menu, urutan, dan ikon yang ditetapkan harus dijaga (catatan: kode saat ini memakai ikon berbeda dari daftar di bagian 4; ini perlu disesuaikan atas keputusan Anda).
2. Tidak menambah menu utama, tidak menghapus menu utama, tidak mengganti nama menu.
3. Home = dashboard utama Guru Mapel (ringkasan kehadiran, perkembangan kelas, aksi cepat, informasi yang perlu diperhatikan, aktivitas terbaru, ringkasan mingguan).
4. Jadwal: menu jadwal mengajar; info jadwal berdasarkan hari dan waktu; pertahankan integrasi jadwal yang ada.
5. Absen: halaman pemilihan kelas, halaman absensi siswa, face recognition yang membuka kamera saat halaman pemindaian dibuka, input absensi manual cepat, status Hadir/Terlambat/Izin/Sakit/Alpa, tombol simpan/finalisasi, rekap absensi dengan filter periode dan riwayat kehadiran.
6. Kelas: menu yang disepakati — Ringkapan Kelas, Statistik Pembelajaran, Daftar Siswa, Nilai.
7. **Hilangkan menu "Rekap Semua Mapel" dari portal Guru Mapel**; Rekap semua mata pelajaran adalah kewenangan Wali Kelas.
8. **Statistik Pembelajaran** hanya menampilkan data mata pelajaran yang diampu guru.
9. **Nilai**: input cepat dan ringkas, kurangi langkah tidak perlu, mudah memilih siswa dan jenis penilaian, daftar nilai terstruktur; pertahankan mekanisme penyimpanan nilai yang ada.
10. Ringkapan Kelas: jumlah siswa, ringkasan kehadiran, rata-rata nilai, ketuntasan belajar, perkembangan siswa, informasi yang perlu perhatian, akses cepat ke halaman terkait.
11. Statistik Pembelajaran: fokus analisis akademik, distribusi nilai, perkembangan nilai, ketuntasan belajar, evaluasi hasil belajar, siswa dengan peningkatan/penurunan performa, siswa yang membutuhkan pendampingan; jangan menyamakan dengan Rekap Absensi atau Ringkapan Kelas.
12. Gunakan komponen visual yang konsisten; satu gaya desain untuk semua halaman; responsif dengan prioritas penggunaan melalui smartphone.

## 12. Komponen frontend yang dapat digunakan kembali

- Tema/tokens: `AppColors`/`AppTheme` (`lib/core/theme.dart`), `GuruDesignTokens` (`lib/features/guru/theme/guru_design_tokens.dart`).
- Widget bersama: `CustomCard`, `TwoColumnGrid`, `ScreenScaffold`, `EmptyState`, `AppToast`, tabel/komponen data (`lib/widgets/`), `CustomButton`, `form_fields`, `status_badge`, `async_body`, chart helper (`axis_chart`, `classification_chart`, `academic_charts`), `report_sections`.
- Komponen Guru Mapel: `PeriodSelector`, face overlays (`face_guide_overlay`, `face_oval_overlay`).
- Navigasi: `goTab`, `tabNavigatorKeys`, `pushPage`, `openTarget`, model `NavTarget`/`AppRoute`.

## 13. Integrasi backend yang harus dipertahankan

Endpoint utama yang digunakan oleh aplikasi Guru Mapel (FastAPI, prefix umum `/api/v1` saat dijalankan):

- Auth: `/auth/login`, `/auth/me`, `/auth/logout`, forgot/reset password.
- Kelas: `/guru/classes`, `/guru/classes/{kode}`, `/guru/classes/{kode}/subjects`, `/guru/classes/{kode}/recap`, `/guru/classes/{kode}/classification`, `/guru/classes/{kode}/report`, riwayat siswa/kelas.
- Jadwal: `/lesson-schedule/classes/{kode}`.
- Absen: `PUT /guru/classes/{kode}/attendance/{siswa_id}`, `POST /guru/classes/{kode}/attendance/finish`; face: `POST /guru/classes/{kode}/attendance/face`, `POST /guru/classes/{kode}/students/{siswa_id}/face`, `GET`/`DELETE /guru/classes/{kode}/students/{siswa_id}/face`.
- Nilai: `POST /guru/classes/{kode}/grades`, `/grades/batch`, `/grades/import-excel`, `/grades/template-excel`, `PUT/DELETE /grades/{grade_id}`; kelengkapan/nilai akhir per periode.
- Notifikasi: `GET /notifications`, `POST /notifications/read-all`, `POST /notifications/{id}/read`.
- Face embedder (backend) dikonfigurasi lewat `backend/.env` (`FACE_EMBEDDER`, `FACE_MATCH_THRESHOLD`, `FACE_MIN_MARGIN`, `FACE_MAX_PHOTOS_PER_STUDENT`).

Jangan mengubah endpoint, path, metode, payload, atau perilaku request/response ini.

## 14. Urutan pekerjaan berikutnya

Sesuai rekomendasi audit dan batas perubahan (satu halaman dalam satu tahap):

1. Keputusan eksplisit tentang navigasi utama (ikon/label yang diminta vs yang dipakai; dan varian wali: Home / Hadir / Kelas, tanpa "Jadwal").
2. **Statistik Pembelajaran** (`ClassStatisticsScreen`) — verifikasi konsistensi desain, grafik, dan skoping data ke kelas guru.
3. **Rekap Absensi** (`AttendanceRecapScreen`) — penataan UI/UX dengan filter periode (tanpa mengubah mekanisme penyimpanan).
4. **Ringkapan Kelas** (`ClassSummaryScreen`) — verifikasi kelengkapan (jumlah siswa, kehadiran, rata-rata, ketuntasan, perkembangan, info perhatian, akses cepat).
5. Setelah itu, lanjut ke halaman lain dengan pola yang sama (satu halaman per tahap), selalu menggunakan komponen yang sudah tersedia dan tetap mempertahankan backend/fungsi yang ada.

---

## Catatan perbedaan dengan dokumentasi lain

- `AGENTS.md` (sudah ada) adalah aturan Git dan repo; dokumen ini melengkapi dengan konteks proyek, navigasi, identitas visual, batasan perubahan, dan status halaman. Tidak ada aturan di `AGENTS.md` yang dihapus/diubah.
- `README.md` (sudah ada) berisi panduan menjalankan backend/Flutter, akun demo, dan build PWA. Tidak ada konflik dengan dokumen ini; `README.md` tidak dimodifikasi.
- Setelah sinkronisasi TASK 1, `backend/.pgdata/` dan `backend/.pgpass` sudah tidak ter-track (sesuai aturan di `AGENTS.md`).
