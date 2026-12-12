# Alur kerja git

Setiap orang bekerja di branch fiturnya sendiri, formatnya `feature/<nama>`. Jangan commit langsung ke `develop` atau `main`, dan jangan push ke branch milik orang lain.

Per tugas:
1. Cek posisi branch: `git branch --show-current`. Kalau belum di branch sendiri, `git checkout feature/<nama>`.
2. Sinkronkan dengan develop: `git pull --rebase origin develop`.
3. Kerjakan satu unit perubahan yang utuh.
4. Verifikasi sebelum commit: lint, test, atau jalankan aplikasinya sesuai jenis perubahan.
5. Commit dengan format `tipe(scope): ringkasan` — tipe: feat, fix, test, docs, chore, refactor. Huruf kecil, maksimal 72 karakter.
6. Push ke branch sendiri: `git push origin HEAD`.
7. Merge ke develop setelah verifikasi lolos:
   - `git checkout develop`
   - `git pull --ff-only origin develop`
   - `git merge --no-ff feature/<nama>`
   - `git push origin develop`
   - `git checkout feature/<nama>`

Aturan:
- Satu tugas satu commit yang jelas; jangan mencampur beberapa perubahan sekaligus.
- Konflik diselesaikan di branch sendiri, bukan di develop.
- Jangan push, rebase, atau menghapus branch milik orang lain.
- develop dan main tidak boleh force-push atau rebase.
- Jangan commit file kredensial, konfigurasi lokal, atau hasil build.
- Jangan jalankan reset --hard, clean -fd, atau force-push tanpa konfirmasi.
- Setelah merge, laporkan hash commit, branch tujuan, dan hasil verifikasi.

# Repo dan database

- backend/.pgdata/ dan backend/.pgpass tidak di-track git. Jangan git add keduanya.
- Database lokal tidak dibagikan lewat repo. Bangun sendiri dari kode:
      cd backend
      createdb sdn02
      python -m scripts.init_db
      python -m scripts.seed
- Kalau folder backend/.pgdata hilang setelah pull atau merge, tidak ada yang rusak.
  Pakai database Postgres lokal biasa, lalu jalankan tiga perintah di atas.
- Jangan commit: .env, .pgpass, .pgdata/, .venv/, build/, .dart_tool/, uploads/.
