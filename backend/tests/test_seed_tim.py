from datetime import datetime
from zoneinfo import ZoneInfo

import pytest
from sqlalchemy import func, select

from app.models import Siswa, User
from scripts import seed, seed_tim

JKT = ZoneInfo("Asia/Jakarta")
DOMAIN = "ortu.sdn02pakunden.sch.id"
TEAM = ["Alfan", "Yanuar", "faiq nabil", "fahrul"]


@pytest.fixture
def seeded(app, db):
    app.state.clock = lambda: datetime.now(JKT)
    seed.populate(db, JKT)


def names(db):
    return set(db.scalars(select(Siswa.nama)).all())


def test_adds_team_students_to_class_5a_with_parent_accounts(db, seeded):
    added = seed_tim.add_team(db, DOMAIN)

    assert added == TEAM
    assert set(TEAM) <= names(db)
    emails = set(db.scalars(select(User.email)).all())
    assert {
        f"ortu.yanuar@{DOMAIN}", f"ortu.faiq.nabil@{DOMAIN}", f"ortu.fahrul@{DOMAIN}",
    } <= emails


def test_is_idempotent(db, seeded):
    seed_tim.add_team(db, DOMAIN)
    before = db.scalar(select(func.count()).select_from(Siswa))

    assert seed_tim.add_team(db, DOMAIN) == []
    assert db.scalar(select(func.count()).select_from(Siswa)) == before


def test_nis_taken_by_a_demo_student_is_left_empty_instead_of_failing(db, seeded):
    seed_tim.add_team(db, DOMAIN)

    alfan = db.scalar(select(Siswa).where(Siswa.nama == "Alfan"))
    assert alfan.nis is None  # 2024001 dipakai siswa demo Ahmad


def test_remove_demo_keeps_team_and_frees_nis_for_alfan(db, seeded):
    removed = seed_tim.remove_demo_students(db)
    seed_tim.add_team(db, DOMAIN)

    assert removed >= len(seed.SISWA)
    assert names(db) == set(TEAM)
    assert db.scalar(select(Siswa.nis).where(Siswa.nama == "Alfan")) == "2024001"
    # akun orang tua demo yang tidak punya anak lagi ikut dihapus; "wijaya" dipakai Alfan
    emails = set(db.scalars(select(User.email)).all())
    assert f"ortu.wijaya@{seed.DOMAIN}" in emails
    assert f"ortu.siti@{seed.DOMAIN}" not in emails


def test_requires_class_5a(db):
    with pytest.raises(RuntimeError, match="python -m scripts.seed"):
        seed_tim.add_team(db, DOMAIN)


def _write_face(directory, nama, count=2):
    import json

    (directory / f"wajah_{nama.lower()}.json").write_text(
        json.dumps({"nama": nama, "templates": [
            {"model_version": "facenet-vggface2-512-v1", "embedding": [0.01 * (i + 1)] * 512}
            for i in range(count)
        ]}),
        encoding="utf-8",
    )


def test_import_faces_loads_templates_once_for_a_student_without_face(db, seeded, tmp_path):
    from app.models import WajahSiswa

    seed_tim.add_team(db, DOMAIN)
    _write_face(tmp_path, "Alfan", count=2)

    assert seed_tim.import_faces(db, tmp_path) == ["Alfan"]
    alfan = db.scalar(select(Siswa).where(Siswa.nama == "Alfan"))
    assert db.scalar(select(func.count()).select_from(WajahSiswa).where(WajahSiswa.siswa_id == alfan.id)) == 2

    assert seed_tim.import_faces(db, tmp_path) == []  # sudah punya wajah: tidak ditimpa atau digandakan
    assert db.scalar(select(func.count()).select_from(WajahSiswa).where(WajahSiswa.siswa_id == alfan.id)) == 2


def test_import_faces_ignores_files_for_unknown_students(db, seeded, tmp_path):
    seed_tim.add_team(db, DOMAIN)
    _write_face(tmp_path, "Orang Asing")

    assert seed_tim.import_faces(db, tmp_path) == []


def test_committed_face_file_matches_the_current_embedding_format():
    import json

    path = seed_tim.SEED_DIR / "wajah_alfan.json"
    data = json.loads(path.read_text(encoding="utf-8"))

    assert data["nama"] == "Alfan" and len(data["templates"]) == 5
    for template in data["templates"]:
        assert len(template["embedding"]) == 512
        assert template["model_version"] == "facenet-vggface2-512-v1"
