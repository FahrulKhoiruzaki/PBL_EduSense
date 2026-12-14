"""Kontrak handler/query riwayat. Bisa dijalankan dengan pytest --noconftest.

Tidak ada engine. Session merekam statement SQLAlchemy dari handler asli;
baris untuk tes serialisasi disuplai terpisah, bukan hasil eksekusi SQL.
"""
import re
from datetime import date, datetime
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy.dialects import postgresql
from sqlalchemy.orm import Session

from app.api.deps import get_current_guru, get_now
from app.api.routers.guru import router, student_history
from app.core.database import get_db
from app.core.errors import AppError
from app.models import Guru, Kelas, Siswa
from app.services.parent_service import HISTORY_LIMIT


def sql(statement):
    compiled = statement.compile(dialect=postgresql.dialect(), compile_kwargs={"literal_binds": True})
    return " ".join(str(compiled).split())


def recording_session(*, wali=False, assigned=True, subjects=(29,), student_class=41, rows=()):
    db = Mock(spec_set=Session)
    kelas = Kelas(id=41, wali_kelas_id=703 if wali else 99)
    db.scalar.side_effect = [kelas] if wali else [kelas, 37 if assigned else None]
    db.get.return_value = Siswa(id=503, kelas_id=student_class)
    # Penugasan mapel (hanya guru mapel), lalu riwayat klasifikasi bulanan.
    db.scalars.side_effect = [[]] if wali else [subjects, []]
    # grade_rows, riwayat kehadiran, dan klasifikasi per semester.
    db.execute.return_value.all.side_effect = [rows, [], []]
    return db


def call_history(db):
    return student_history("5A", 503, guru=Guru(id=703), db=db, now=datetime(2026, 12, 1))


def grade_query(db):
    outer = db.execute.call_args_list[0].args[0]
    # 'prev' adalah keluaran LAG. Ambil SELECT pemilik window, bukan WHERE terluar.
    inner = outer.selected_columns.prev.table.element
    return outer, inner


def test_subject_and_cutoff_are_in_the_window_input_before_limit():
    db = recording_session()
    call_history(db)
    assignment = sql(db.scalars.call_args_list[0].args[0])
    assert "mapel_guru.guru_id = 703 AND mapel_guru.kelas_id = 41" in assignment
    db.get.assert_called_once_with(Siswa, 503)

    outer, inner = grade_query(db)
    predicate = sql(inner.whereclause)
    assert "nilai.siswa_id IN (503) AND nilai.mapel_id IN (29) AND" in predicate
    # Pasangan harus berasal dari cutoff siswa yang sama, bukan dari semester kelas.
    # Inner join: tanpa catatan guru ini, tidak ada pasangan yang lolos.
    assert re.search(
        r"\(nilai\.siswa_id, nilai\.periode_id\) IN \(SELECT (\w+)\.siswa_id, periode_akademik\.id "
        r"FROM \(SELECT nilai\.siswa_id AS siswa_id, min\(periode_akademik\.tanggal_mulai\) AS mulai "
        r"FROM nilai JOIN periode_akademik ON periode_akademik\.id = nilai\.periode_id "
        r"WHERE nilai\.dicatat_oleh = 703 AND nilai\.siswa_id IN \(503\) GROUP BY nilai\.siswa_id\) "
        r"AS \1 JOIN periode_akademik ON periode_akademik\.tanggal_mulai >= \1\.mulai\)",
        predicate,
    )
    assert " OR " not in predicate
    assert "lag(nilai.nilai) OVER" in sql(inner) and " LIMIT " not in sql(inner)
    assert sql(outer).endswith(f"LIMIT {HISTORY_LIMIT}")


def test_legacy_assignment_with_no_subject_does_not_become_unrestricted():
    db = recording_session(subjects=())
    call_history(db)
    _, inner = grade_query(db)
    predicate = sql(inner.whereclause)
    assert "nilai.mapel_id IN (NULL) AND (1 != 1)" in predicate
    assert "nilai.dicatat_oleh = 703" in predicate


def test_wali_keeps_student_filter_but_not_teacher_cutoff():
    db = recording_session(wali=True)
    call_history(db)
    _, inner = grade_query(db)
    assert sql(inner.whereclause) == "nilai.siswa_id IN (503)"
    db.scalar.assert_called_once()  # pencarian kelas saja, bukan penugasan mapel


@pytest.mark.parametrize(("assigned", "student_class", "expected"), [(False, 41, 403), (True, 42, 404)])
def test_class_and_membership_are_checked_before_reading_history(assigned, student_class, expected):
    db = recording_session(assigned=assigned, student_class=student_class)
    with pytest.raises(AppError) as exc:
        call_history(db)
    assert exc.value.status_code == expected
    db.execute.assert_not_called()
    db.scalars.assert_not_called()
    if not assigned:
        db.get.assert_not_called()


def test_grade_item_serializes_in_the_flutter_wire_format():
    row = SimpleNamespace(nilai=87, catatan_guru=None, prev=None, komponen="Tugas",
                          tanggal=date(2026, 10, 6), mapel="Mapel Uji")
    db = recording_session(rows=[row])
    app = FastAPI()
    app.include_router(router, prefix="/api/v1")
    app.dependency_overrides[get_db] = lambda: db
    app.dependency_overrides[get_current_guru] = lambda: Guru(id=703)
    app.dependency_overrides[get_now] = lambda: datetime(2026, 12, 1)
    with TestClient(app) as client:
        response = client.get("/api/v1/guru/classes/5A/students/503/history")
    assert response.status_code == 200
    assert response.json() == [{
        "jenis": "nilai", "tanggal": "2026-10-06", "judul": "Mapel Uji 87",
        "keterangan": "Nilai pertama untuk komponen ini.",
    }]
