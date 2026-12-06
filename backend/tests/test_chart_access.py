"""Otorisasi grafik akademik (Revisi Final): batas riwayat guru mapel, riwayat kelas wali,
dan laporan admin — semuanya ditegakkan di server."""

from datetime import date
from decimal import Decimal

import pytest

from app.models import Nilai
from tests.factories import assign, make_component, make_guru
from tests.test_academic import API, ADMIN, GURU, L, N, adm, auth, grade, world  # noqa: F401 (fixture)


@pytest.fixture
def cutoff(db, world):
    """Nilai ahmad: lalu (BIN 60, tanpa pencatat) dan kini (BIN lengkap 86, dicatat Andi).
    Siti hanya punya nilai kini yang dicatat Andi. Batas Andi = mulai periode kini.
    """
    kini, lalu = world["kini"], world["lalu"]
    tugas = make_component(db, kini, world["bin"], "Tugas", L, 40)
    uas = make_component(db, kini, world["bin"], "UAS", L, 60)
    make_component(db, kini, world["mtk"], "Kuis", N)
    old = make_component(db, lalu, world["bin"], "Tugas", L)

    r1 = grade(db, world["ahmad"], tugas, 80)
    r2 = grade(db, world["ahmad"], uas, 90)
    r3 = grade(db, world["siti"], tugas, 70)
    grade(db, world["ahmad"], old, 60, day=date(2026, 3, 2))  # nilai lama: tanpa pencatat
    # `grade()` tidak mengisi dicatat_oleh; set eksplisit untuk pengujian batas akses.
    set_recorder(db, [r1, r2, r3], world["andi"])


def set_recorder(db, rows, guru):
    for row in rows:
        row.dicatat_oleh = guru.id
    db.commit()


class TestSubjectTeacherCutoff:
    """Riwayat guru mapel dimulai hanya dari semester pertama guru mencatat nilai siswa itu."""

    def report(self, client, headers, siswa, query=""):
        return client.get(f"{GURU}/classes/5A/students/{siswa.id}/report{query}", headers=headers)

    def test_history_starts_only_from_first_recorded_semester(self, client, auth, world, cutoff):
        # Andi baru mencatat nilai untuk ahmad di periode kini; nilai periode lalu dicatat
        # orang lain, sehingga riwayat Andi hanya berisi periode kini.
        body = self.report(client, auth("andi@contoh.id"), world["ahmad"]).json()
        assert [h["periode"]["id"] for h in body["riwayat"]] == [world["kini"].id]
        assert [(m["nama"], m["nilai_akhir"]) for m in body["riwayat"][0]["mapel"]] == [
            ("Bahasa Indonesia", 86.0),
        ]

    def test_history_cuts_off_before_first_recorded_semester(self, client, auth, world, cutoff, db):
        # Guru baru mengampu 5A tapi baru mencatat nilai di periode kini: periode lalu
        # disembunyikan dari riwayatnya.
        baru = make_guru(db, "baru@contoh.id", "Pak Baru")
        assign(db, baru, world["a"], world["bin"])
        # Pindahkan pencatatan nilai ahmad periode kini ke guru baru; nilai lalu tetap Andi.
        kini_rows = db.query(Nilai).filter(
            Nilai.siswa_id == world["ahmad"].id, Nilai.periode_id == world["kini"].id
        ).all()
        set_recorder(db, kini_rows, baru)
        body = self.report(client, auth("baru@contoh.id"), world["ahmad"]).json()
        assert [h["periode"]["id"] for h in body["riwayat"]] == [world["kini"].id]

    def test_teacher_who_never_recorded_grades_gets_empty_history(self, client, auth, world, cutoff, db):
        # Guru yang mengampu kelas tetapi belum pernah mencatat nilai siswa itu tidak
        # melihat riwayat periode mana pun.
        baru = make_guru(db, "baru@contoh.id", "Pak Baru")
        assign(db, baru, world["a"], world["bin"])
        body = self.report(client, auth("baru@contoh.id"), world["ahmad"]).json()
        assert body["riwayat"] == []

    def test_cutoff_survives_direct_period_query(self, client, auth, world, cutoff):
        # Manipulasi API langsung: minta periode lalu secara eksplisit tetap tidak membuka
        # riwayat sebelum batas — periode lalu tidak muncul di riwayat.
        body = self.report(client, auth("andi@contoh.id"), world["ahmad"],
                           f"?periode_id={world['lalu'].id}").json()
        assert body["periode"]["id"] == world["lalu"].id
        assert [h["periode"]["id"] for h in body["riwayat"]] == [world["kini"].id]


class TestWaliScope:
    def test_wali_class_history_lists_each_period_separately(self, client, auth, world, cutoff):
        body = client.get(f"{GURU}/classes/5A/report/history", headers=auth("rina@contoh.id")).json()
        assert [r["periode"]["id"] for r in body["riwayat"]] == [world["lalu"].id, world["kini"].id]
        lalu_row, kini_row = body["riwayat"]
        by_name_lalu = {m["nama"]: m["rata_rata"] for m in lalu_row["mapel"]}
        by_name_kini = {m["nama"]: m["rata_rata"] for m in kini_row["mapel"]}
        assert by_name_lalu["Bahasa Indonesia"] == 60.0
        assert by_name_kini["Bahasa Indonesia"] == 86.0
        # Mapel tanpa nilai lengkap punya rata-rata None (bukan nol).
        assert by_name_lalu.get("Matematika") is None
        # Rata-rata periode = rata-rata dari rata-rata per mapel (hanya yang tidak None).
        assert (lalu_row["rata_rata"], kini_row["rata_rata"]) == (60.0, 86.0)

    def test_class_history_rejects_subject_teacher(self, client, auth, world, cutoff):
        assert client.get(f"{GURU}/classes/5A/report/history",
                          headers=auth("andi@contoh.id")).status_code == 403

    def test_wali_student_history_unchanged_no_cutoff(self, client, auth, world, cutoff):
        body = client.get(f"{GURU}/classes/5A/students/{world['ahmad'].id}/report",
                          headers=auth("rina@contoh.id")).json()
        assert [h["periode"]["id"] for h in body["riwayat"]] == [world["lalu"].id, world["kini"].id]


class TestAdminReports:
    def test_admin_class_report_all_subjects(self, client, adm, world, cutoff):
        body = client.get(f"{ADMIN}/classes/5A/report", headers=adm).json()
        assert {m["kode"] for m in body["mapel"]} == {"BIN", "MTK", "PJOK"}
        bin_ = next(m for m in body["mapel"] if m["kode"] == "BIN")
        assert (bin_["lengkap"], bin_["rata_rata"]) == (1, 86.0)

    def test_admin_student_report_all_subjects(self, client, adm, world, cutoff):
        body = client.get(f"{ADMIN}/classes/5A/students/{world['ahmad'].id}/report",
                          headers=adm).json()
        assert {m["kode"] for m in body["mapel"]} == {"BIN", "MTK", "PJOK"}
        assert [h["periode"]["id"] for h in body["riwayat"]] == [world["lalu"].id, world["kini"].id]

    def test_admin_class_history_all_subjects(self, client, adm, world, cutoff):
        body = client.get(f"{ADMIN}/classes/5A/report/history", headers=adm).json()
        assert [r["periode"]["id"] for r in body["riwayat"]] == [world["lalu"].id, world["kini"].id]
        assert body["riwayat"][1]["rata_rata"] == 86.0

    def test_admin_report_requires_admin_token(self, client, auth, world, cutoff):
        assert client.get(f"{ADMIN}/classes/5A/report",
                          headers=auth("andi@contoh.id")).status_code in (401, 403)
        assert client.get(f"{ADMIN}/classes/5A/report").status_code == 401
        assert client.get(f"{ADMIN}/classes/5A/students/{world['ahmad'].id}/report",
                          headers=auth("rina@contoh.id")).status_code in (401, 403)


class TestNoZeroForMissing:
    def test_period_without_full_grades_has_null_average_not_zero(self, client, auth, world, db):
        kini = world["kini"]
        tugas = make_component(db, kini, world["bin"], "Tugas", L, 40)
        uas = make_component(db, kini, world["bin"], "UAS", L, 60)
        grade(db, world["siti"], tugas, 70)  # belum lengkap: tanpa nilai akhir
        # Laporan kelas wali: rata_rata BIN None (bukan 0) karena tidak ada siswa lengkap.
        body = client.get(f"{GURU}/classes/5A/report", headers=auth("rina@contoh.id")).json()
        bin_ = next(m for m in body["mapel"] if m["kode"] == "BIN")
        assert bin_["rata_rata"] is None
        # Riwayat kelas: periode itu muncul dengan rata_rata None, bukan 0.
        hist = client.get(f"{GURU}/classes/5A/report/history", headers=auth("rina@contoh.id")).json()
        row = next(r for r in hist["riwayat"] if r["periode"]["id"] == kini.id)
        assert row["rata_rata"] is None
        assert row["mapel"][0]["rata_rata"] is None
