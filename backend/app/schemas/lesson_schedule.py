from pydantic import BaseModel, Field


class JadwalOut(BaseModel):
    id: int
    kelas_id: int
    hari: int
    jam_mulai: str
    jam_selesai: str
    mapel_id: int | None
    mapel: str | None
    guru_id: int | None
    guru: str | None
    ruangan: str


class JadwalIn(BaseModel):
    kode_kelas: str = Field(min_length=1, max_length=10)
    hari: int = Field(ge=1, le=7)
    jam_mulai: str = Field(pattern=r"^\d{2}:\d{2}(?::\d{2})?$")
    jam_selesai: str = Field(pattern=r"^\d{2}:\d{2}(?::\d{2})?$")
    mapel_id: int | None = None
    guru_id: int | None = None
    ruangan: str = Field(default="", max_length=100)
