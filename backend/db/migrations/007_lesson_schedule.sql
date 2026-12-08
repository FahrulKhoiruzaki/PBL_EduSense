-- Jadwal pelajaran per kelas. Jalankan SETELAH 005 (butuh mata_pelajaran). Idempoten.

BEGIN;

CREATE TABLE IF NOT EXISTS jadwal_pelajaran (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kelas_id    bigint      NOT NULL REFERENCES kelas (id) ON DELETE CASCADE,
  hari        smallint    NOT NULL CHECK (hari BETWEEN 1 AND 7),
  jam_mulai   time        NOT NULL,
  jam_selesai time        NOT NULL,
  mapel_id    bigint      REFERENCES mata_pelajaran (id) ON DELETE RESTRICT,
  guru_id     bigint      REFERENCES guru (id) ON DELETE SET NULL,
  ruangan     text        NOT NULL DEFAULT '',
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  CHECK (jam_selesai > jam_mulai)
);
CREATE INDEX IF NOT EXISTS jadwal_pelajaran_kelas_hari_idx ON jadwal_pelajaran (kelas_id, hari, jam_mulai);
CREATE INDEX IF NOT EXISTS jadwal_pelajaran_guru_idx ON jadwal_pelajaran (guru_id);

COMMIT;
