# PBL_EduSense

EduSense — sistem informasi sekolah SDN 02 Pakunden (Flutter + FastAPI).

## Menjalankan aplikasi

- **Aplikasi Guru (native/mobile):** `flutter run -t lib/main.dart`
- **Website Sekolah + Portal Orang Tua + Panel Admin (web):** `flutter run -t lib/main_website.dart -d chrome`

Detail lengkap ada di [`backend/README.md`](backend/README.md).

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
