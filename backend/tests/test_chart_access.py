"""Otorisasi grafik akademik (Revisi Final): batas riwayat guru mapel, riwayat kelas wali,
dan laporan admin — semuanya ditegakkan di server."""

from datetime import date
from decimal import Decimal

import pytest

from app.models import Absensi, Nilai
from app.models.base import StatusAbsensi
from app.services import grading_service, parent_service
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
    kuis = make_component(db, kini, world["mtk"], "Kuis", N)
    old = make_component(db, lalu, world["bin"], "Tugas", L)

    r1 = grade(db, world["ahmad"], tugas, 80)
    r2 = grade(db, world["ahmad"], uas, 90)
    r3 = grade(db, world["siti"], tugas, 70)
    grade(db, world["ahmad"], old, 60, day=date(2026, 3, 2))  # nilai lama: tanpa pencatat
    # `grade()` tidak mengisi dicatat_oleh; set eksplisit untuk pengujian batas akses.
    set_recorder(db, [r1, r2, r3], world["andi"])
    return {"tugas": tugas, "kuis": kuis, "old": old, "visible": [r1, r2, r3]}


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
        # Pindahkan pencatatan periode kini ke guru baru; nilai lalu tetap tanpa pencatat.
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

    def test_selected_period_before_cutoff_keeps_metadata_not_scores(self, client, auth, world, cutoff):
        body = self.report(client, auth("andi@contoh.id"), world["ahmad"],
                           f"?periode_id={world['lalu'].id}").json()
        assert body["periode"]["id"] == world["lalu"].id
        assert [h["periode"]["id"] for h in body["riwayat"]] == [world["kini"].id]
        assert body["ringkasan"]["rata_rata_nilai_akhir"] is None
        assert body["skor_literasi"] is body["skor_numerasi"] is body["klasifikasi"] is None
        assert body["tren"]["literasi"] == body["tren"]["numerasi"] == []
        assert all(m["nilai_akhir"] is None and m["komponen_terisi"] == 0 for m in body["mapel"])
        assert all(k["nilai"] is None and k["jumlah_nilai"] == 0 for m in body["mapel"] for k in m["komponen"])


@pytest.fixture
def mixed_grades(db, world, cutoff):
    # Andi mencatat Siti sejak semester lalu, Ahmad baru semester kini, Dimas belum pernah.
    march = date(2026, 3, 2)
    old_siti = grade(db, world["siti"], cutoff["old"], 76, march)
    set_recorder(db, [old_siti], world["andi"])
    # MTK Ahmad lebih awal dari tanggal input Andi, tapi masih di semester yang sama.
    mtk = grade(db, world["ahmad"], cutoff["kuis"], 88, date(2026, 8, 1))
    dimas = grade(db, world["dimas"], cutoff["tugas"], 41)
    other = make_component(db, world["kini"], world["pjok"], "Praktik", L)
    pjok = grade(db, world["ahmad"], other, 32)
    set_recorder(db, [mtk, dimas, pjok], world["rina"])
    db.add_all([
        Absensi(siswa_id=world["ahmad"].id, tanggal=march, status=StatusAbsensi.SAKIT),
        Nilai(siswa_id=world["ahmad"].id, kategori=L, jenis_ujian="UH", nilai=Decimal(54),
              tanggal=date(2026, 9, 2)),
    ])
    db.flush()
    for periode in (world["kini"], world["lalu"]):
        grading_service.recompute(db, periode)
    db.commit()
    return {r.id for r in [*cutoff["visible"], old_siti, mtk]}


class TestIndividualReadScope:
    def test_timeline_matches_visible_semesters_and_subjects(self, client, auth, world, mixed_grades):
        url = f"{GURU}/classes/5A/students"
        headers = auth("andi@contoh.id")
        items = client.get(f"{url}/{world['ahmad'].id}/history", headers=headers).json()
        assert sorted(i["judul"] for i in items if i["jenis"] == "nilai") == [
            "Bahasa Indonesia 80", "Bahasa Indonesia 90", "Matematika 88",
        ]
        assert any(i["jenis"] == "kehadiran" and i["tanggal"] == "2026-03-02" for i in items)
        items = client.get(f"{url}/{world['dimas'].id}/history", headers=headers).json()
        assert not any(i["jenis"] == "nilai" for i in items)

    def test_timeline_limit_counts_only_visible_items(self, client, auth, world, mixed_grades, monkeypatch):
        monkeypatch.setattr(parent_service, "HISTORY_LIMIT", 1)
        path = f"{GURU}/classes/5A/students/{world['ahmad'].id}/history"
        item, = client.get(path, headers=auth("andi@contoh.id")).json()
        assert (item["jenis"], item["judul"]) == ("nilai", "Bahasa Indonesia 90")

    def test_detail_preserves_input_metadata_and_scopes_scores(self, client, auth, world, mixed_grades):
        url = f"{GURU}/classes/5A/students"
        headers = auth("andi@contoh.id")
        body = client.get(f"{url}/{world['ahmad'].id}/report", headers=headers).json()
        assert {m["kode"]: m["nilai_akhir"] for m in body["mapel"]} == {"BIN": 86.0, "MTK": 88.0}
        assert body["nilai_tanpa_mapel"] == 0
        assert (body["skor_literasi"], body["skor_numerasi"]) == (86.0, 88.0)
        assert body["tren"]["literasi"] == [{"tanggal": "2026-08-31", "nilai": 85.0, "jumlah": 2}]
        empty = client.get(f"{url}/{world['dimas'].id}/report", headers=headers).json()
        assert empty["riwayat"] == [] and empty["tren"]["literasi"] == []
        assert {m["kode"] for m in empty["mapel"]} == {"BIN", "MTK"}
        assert all(m["status"] == "belum_dinilai" for m in empty["mapel"])

    def test_class_lists_use_each_students_cutoff_not_the_class_average(self, client, auth, world, mixed_grades):
        url = f"{GURU}/classes/5A"
        params = {"periode_id": world["lalu"].id}
        headers = auth("andi@contoh.id")
        detail = client.get(url, params=params, headers=headers).json()
        assert [(r["siswa_id"], r["nilai"]) for r in detail["nilai"]] == [(world["siti"].id, 76.0)]
        assert detail["rata_literasi"] == 68  # (60 + 76) / 2, agregat tetap utuh.
        assert {s["nama"]: s["literasi"] for s in detail["siswa"]} == {"Ahmad": 0, "Siti": 76, "Dimas": 0}
        matrix = client.get(f"{url}/report", params=params, headers=headers).json()
        assert next(m["rata_rata"] for m in matrix["mapel"] if m["kode"] == "BIN") == 68.0
        recap = client.get(f"{url}/recap", params={**params, "mapel_id": world["bin"].id}, headers=headers).json()
        expected = {"Ahmad": None, "Siti": 76.0, "Dimas": None}
        assert {s["nama"]: s["nilai_akhir"] for s in recap["siswa"]} == expected
        for s in matrix["siswa"]:
            cell = next(n for n in s["nilai"] if n["mapel_id"] == world["bin"].id)
            assert cell["nilai_akhir"] == expected[s["nama"]]
            assert cell["komponen_terisi"] == int(s["nama"] == "Siti")
        assert recap["perkembangan"][0]["rata_rata"] == 68.0

    def test_activity_only_lists_visible_grade_ids(self, app, client, auth, cutoff, mixed_grades):
        # Samakan jendela aktivitas dengan waktu fixture, bukan tanggal komputer penguji.
        now = cutoff["visible"][0].updated_at
        app.state.clock = lambda: now
        items = client.get(f"{GURU}/activities", headers=auth("andi@contoh.id")).json()
        assert {i["target_id"] for i in items if i["target"] == "nilai"} == mixed_grades

    def test_unrestricted_readers_keep_old_details(self, client, auth, adm, world, mixed_grades):
        sid = world["ahmad"].id
        for path, headers in (
            (f"{GURU}/classes/5A/students/{sid}", auth("rina@contoh.id")),
            (f"{ADMIN}/classes/5A/students/{sid}", adm),
            (f"{API}/ortu/children/{sid}", auth("ortu.ahmad@contoh.id")),
        ):
            response = client.get(f"{path}/report", params={"periode_id": world["lalu"].id}, headers=headers)
            assert response.status_code == 200
            body = response.json()
            assert next(m["nilai_akhir"] for m in body["mapel"] if m["kode"] == "BIN") == 60.0
            assert body["skor_literasi"] == 60.0 and body["tren"]["literasi"][0]["nilai"] == 60.0
            assert body["kehadiran"]["sakit"] == 1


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
