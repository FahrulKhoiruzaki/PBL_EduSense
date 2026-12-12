# Alur kerja git

Semua perubahan dikerjakan di branch feature/fanani. Jangan commit langsung ke develop atau main.

Per tugas:
1. git checkout feature/fanani lalu git pull --rebase origin feature/fanani.
2. Kerjakan satu unit perubahan yang utuh.
3. Verifikasi sebelum commit: lint, test, atau jalankan aplikasinya sesuai jenis perubahan.
4. Commit dengan format tipe(scope): ringkasan - tipe: feat, fix, test, docs, chore, refactor. Huruf kecil, maksimal 72 karakter.
5. git push origin feature/fanani.
6. Merge ke develop setelah verifikasi lolos:
     git checkout develop
     git pull --ff-only origin develop
     git merge --no-ff feature/fanani
     git push origin develop
     git checkout feature/fanani

Aturan:
- Satu tugas satu commit yang jelas; jangan mencampur beberapa perubahan sekaligus.
- Konflik diselesaikan di branch kerja, bukan di develop.
- develop dan main tidak boleh force-push atau rebase.
- Jangan commit file rahasia, file lokal, atau hasil build.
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
