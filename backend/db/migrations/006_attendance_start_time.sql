-- Jam mulai absen: sebelum jam ini absensi hari ini belum bisa dicatat. Kosong = tanpa batas.
-- Hanya menambah kolom; idempoten.

BEGIN;

ALTER TABLE pengaturan_sekolah ADD COLUMN IF NOT EXISTS jam_mulai_absen time;

COMMIT;
