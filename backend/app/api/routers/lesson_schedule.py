from datetime import time

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from app.api.deps import get_current_admin, get_current_guru
from app.api.guru_access import get_class
from app.core.database import get_db
from app.core.errors import AppError
from app.models import Admin, Guru, JadwalPelajaran, MataPelajaran
from app.schemas.lesson_schedule import JadwalIn, JadwalOut


def _class_id_from_code(db: Session, kode: str) -> int:
    return get_class(db, kode).id

router = APIRouter(prefix="/lesson-schedule", tags=["jadwal-pelajaran"])


def _time_from_str(value: str) -> time:
    parts = value.split(":")
    hour = int(parts[0])
    minute = int(parts[1])
    second = int(parts[2]) if len(parts) > 2 else 0
    return time(hour, minute, second)


def _to_out(j: JadwalPelajaran) -> JadwalOut:
    return JadwalOut(
        id=j.id,
        kelas_id=j.kelas_id,
        hari=j.hari,
        jam_mulai=j.jam_mulai.strftime("%H:%M"),
        jam_selesai=j.jam_selesai.strftime("%H:%M"),
        mapel_id=j.mapel_id,
        mapel=j.mapel.nama if j.mapel else None,
        guru_id=j.guru_id,
        guru=j.guru.nama if j.guru else None,
        ruangan=j.ruangan,
    )


@router.get("/classes/{kode}", response_model=list[JadwalOut])
def list_schedule(
    kode: str,
    hari: int | None = Query(default=None),
    _: Guru = Depends(get_current_guru),
    db: Session = Depends(get_db),
):
    """Guru melihat jadwal pelajaran kelas."""
    kelas = get_class(db, kode)
    stmt = db.query(JadwalPelajaran).filter(JadwalPelajaran.kelas_id == kelas.id)
    if hari is not None:
        stmt = stmt.filter(JadwalPelajaran.hari == hari)
    return [_to_out(j) for j in stmt.order_by(JadwalPelajaran.hari, JadwalPelajaran.jam_mulai)]


@router.get("/admin/classes/{kode}", response_model=list[JadwalOut])
def admin_list_schedule(
    kode: str,
    hari: int | None = Query(default=None),
    _: Admin = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Admin melihat jadwal pelajaran kelas."""
    kelas = get_class(db, kode)
    stmt = db.query(JadwalPelajaran).filter(JadwalPelajaran.kelas_id == kelas.id)
    if hari is not None:
        stmt = stmt.filter(JadwalPelajaran.hari == hari)
    return [_to_out(j) for j in stmt.order_by(JadwalPelajaran.hari, JadwalPelajaran.jam_mulai)]


@router.post("/admin", response_model=JadwalOut, status_code=201)
def create_schedule(
    body: JadwalIn,
    _: Admin = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    if body.mapel_id is not None and db.get(MataPelajaran, body.mapel_id) is None:
        raise AppError(422, "Mata pelajaran tidak ditemukan.")
    j = JadwalPelajaran(
        kelas_id=_class_id_from_code(db, body.kode_kelas),
        hari=body.hari,
        jam_mulai=_time_from_str(body.jam_mulai),
        jam_selesai=_time_from_str(body.jam_selesai),
        mapel_id=body.mapel_id,
        guru_id=body.guru_id,
        ruangan=body.ruangan,
    )
    db.add(j)
    db.commit()
    db.refresh(j)
    return _to_out(j)


@router.put("/admin/{jadwal_id}", response_model=JadwalOut)
def update_schedule(
    jadwal_id: int,
    body: JadwalIn,
    _: Admin = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    j = db.get(JadwalPelajaran, jadwal_id)
    if j is None:
        raise AppError(404, "Jadwal tidak ditemukan.")
    if body.mapel_id is not None and db.get(MataPelajaran, body.mapel_id) is None:
        raise AppError(422, "Mata pelajaran tidak ditemukan.")
    j.kelas_id = _class_id_from_code(db, body.kode_kelas)
    j.hari = body.hari
    j.jam_mulai = _time_from_str(body.jam_mulai)
    j.jam_selesai = _time_from_str(body.jam_selesai)
    j.mapel_id = body.mapel_id
    j.guru_id = body.guru_id
    j.ruangan = body.ruangan
    db.commit()
    db.refresh(j)
    return _to_out(j)


@router.delete("/admin/{jadwal_id}", status_code=204)
def delete_schedule(
    jadwal_id: int,
    _: Admin = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    j = db.get(JadwalPelajaran, jadwal_id)
    if j is None:
        raise AppError(404, "Jadwal tidak ditemukan.")
    db.delete(j)
    db.commit()
