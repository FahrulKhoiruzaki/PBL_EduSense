#!/usr/bin/env python
"""Pembaca workbook "Rekap Nilai 6A/6B/6C" -> JSON ternormalisasi + validasi struktur.

    python3 scripts/read_rekap_workbook.py <workbook.xlsx> [--json KELUARAN.json]

Dipakai oleh ``scripts.import_rekap_nilai``. Membutuhkan ``openpyxl``; tidak harus openpyxl
yang terpasang di venv backend — skrip impor akan mencari interpreter Python yang memilikinya.

Skrip ini sengaja KETAT: setiap asumsi tentang tata letak workbook (jumlah sheet, nama sheet,
header mapel, header tingkat, jumlah siswa, kelengkapan nilai, keunikan nama) diperiksa dan
kegagalan apa pun menghentikan proses dengan kode keluar != 0. Tujuannya agar impor tidak
pernah berjalan di atas tebakan, dan agar angka yang keluar selalu persis dari sel sumber.

Nilai ditulis sebagai string desimal eksak (``Decimal(str(sel))``) sehingga presisi sumber
tidak hilang oleh float; pembulatan ke kolom ``numeric(5,2)`` diputuskan di skrip impor dan
dicatat, bukan disembunyikan di sini.
"""

from __future__ import annotations

import argparse
import json
import sys
from decimal import Decimal, InvalidOperation
from pathlib import Path

EXPECTED_SHEETS = ("Kelas 6A", "Kelas 6B", "Kelas 6C")
EXPECTED_SUBJECTS = ("Bahasa Indonesia", "Matematika", "Bahasa Inggris")
EXPECTED_LEVELS = (3, 4, 5, 6)
EXPECTED_STUDENTS_PER_SHEET = 28
FIRST_DATA_ROW = 5
NO_COL, NAME_COL, FIRST_VALUE_COL = 1, 2, 3


class WorkbookError(RuntimeError):
    """Struktur workbook tidak sesuai harapan; impor tidak boleh dilanjutkan."""


def _text(value: object) -> str:
    return "" if value is None else str(value).strip()


def _exact_number(value: object, where: str) -> str:
    """Kembalikan nilai sel sebagai string desimal eksak (tanpa pembulatan)."""
    if value is None or (isinstance(value, str) and not value.strip()):
        raise WorkbookError(f"{where}: sel kosong, padahal rekap seharusnya lengkap.")
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, bool):  # True/1 tidak masuk akal sebagai nilai rapor
        raise WorkbookError(f"{where}: bertipe boolean, bukan angka.")
    if isinstance(value, (int, float)):
        return str(Decimal(str(value)))
    try:
        return str(Decimal(str(value).strip().replace(",", ".")))
    except InvalidOperation as exc:
        raise WorkbookError(f"{where}: {value!r} bukan angka.") from exc


def _check_headers(ws, sheet: str) -> None:
    """Pastikan tata letak header sama di ketiga sheet (case-insensitive)."""
    if _text(ws.cell(row=3, column=NO_COL).value).lower() != "no":
        raise WorkbookError(f"{sheet}: sel A3 seharusnya 'No', isinya {ws.cell(row=3, column=NO_COL).value!r}.")
    if _text(ws.cell(row=3, column=NAME_COL).value).lower() != "nama":
        raise WorkbookError(f"{sheet}: sel B3 seharusnya 'Nama', isinya {ws.cell(row=3, column=NAME_COL).value!r}.")

    for offset, subject in enumerate(EXPECTED_SUBJECTS):
        col = FIRST_VALUE_COL + offset * len(EXPECTED_LEVELS)
        got = _text(ws.cell(row=3, column=col).value)
        if got.lower() != subject.lower():
            raise WorkbookError(
                f"{sheet}: header mapel kolom {col} baris 3 seharusnya {subject!r}, isinya {got!r}."
            )
        for level_offset, level in enumerate(EXPECTED_LEVELS):
            header = _text(ws.cell(row=4, column=col + level_offset).value)
            if header.lower() != f"kelas {level}":
                raise WorkbookError(
                    f"{sheet}: header tingkat kolom {col + level_offset} baris 4 seharusnya "
                    f"'Kelas {level}', isinya {header!r}."
                )


def _read_sheet(ws, sheet: str) -> list[dict]:
    if not sheet.startswith("Kelas "):
        raise WorkbookError(f"Nama sheet {sheet!r} tidak memakai pola 'Kelas <rombel>'.")
    kelas = sheet.split(" ", 1)[1].strip()
    _check_headers(ws, sheet)

    students: list[dict] = []
    row = FIRST_DATA_ROW
    while True:
        nama = ws.cell(row=row, column=NAME_COL).value
        nomor = ws.cell(row=row, column=NO_COL).value
        if nama is None and nomor is None:
            break
        if nama is None or not str(nama).strip():
            raise WorkbookError(f"{sheet} baris {row}: ada nomor tetapi nama kosong.")
        nomor_int = int(str(nomor).strip()) if nomor is not None else len(students) + 1
        if nomor_int != len(students) + 1:
            raise WorkbookError(
                f"{sheet} baris {row}: kolom No = {nomor_int}, diharapkan {len(students) + 1} "
                "(urutan/nomor siswa tidak boleh diubah)."
            )
        values: dict[str, str] = {}
        for subject_offset, subject in enumerate(EXPECTED_SUBJECTS):
            for level_offset, level in enumerate(EXPECTED_LEVELS):
                col = FIRST_VALUE_COL + subject_offset * len(EXPECTED_LEVELS) + level_offset
                values[f"{subject}|{level}"] = _exact_number(
                    ws.cell(row=row, column=col).value,
                    f"{sheet} baris {row} ({nama!r}) kolom {col} [{subject} Kelas {level}]",
                )
        students.append(
            {
                "sheet": sheet,
                "kelas": kelas,
                "no": nomor_int,
                "nama": str(nama),
                "nama_ada_spasi_liar": str(nama) != str(nama).strip(),
                "values": values,
            }
        )
        row += 1

    if len(students) != EXPECTED_STUDENTS_PER_SHEET:
        raise WorkbookError(
            f"{sheet}: terbaca {len(students)} siswa, diharapkan {EXPECTED_STUDENTS_PER_SHEET}."
        )
    return students


def read_workbook(path: Path) -> dict:
    try:
        from openpyxl import load_workbook
    except ModuleNotFoundError as exc:  # pragma: no cover - tergantung lingkungan
        raise SystemExit(
            "openpyxl tidak tersedia pada interpreter ini. Jalankan dengan Python yang punya "
            "openpyxl, atau lewat scripts.import_rekap_nilai --reader-python <python>."
        ) from exc

    if not path.is_file():
        raise WorkbookError(f"Workbook tidak ditemukan: {path}")

    wb = load_workbook(path, data_only=True, read_only=False)
    if tuple(wb.sheetnames) != EXPECTED_SHEETS and set(wb.sheetnames) != set(EXPECTED_SHEETS):
        raise WorkbookError(f"Sheet workbook {wb.sheetnames}, diharapkan {list(EXPECTED_SHEETS)}.")

    students: list[dict] = []
    for sheet in EXPECTED_SHEETS:  # urutan kanonik, bukan urutan fisik file
        if sheet not in wb.sheetnames:
            raise WorkbookError(f"Sheet {sheet!r} tidak ada di workbook.")
        students.extend(_read_sheet(wb[sheet], sheet))
    wb.close()

    per_sheet = {kelas: 0 for kelas in ("6A", "6B", "6C")}
    for student in students:
        per_sheet[student["kelas"]] = per_sheet.get(student["kelas"], 0) + 1

    seen: dict[str, str] = {}
    duplicates: list[str] = []
    for student in students:
        key = student["nama"].strip().lower()
        if key in seen:
            duplicates.append(f"{student['nama']!r} ({seen[key]} & {student['sheet']})")
        else:
            seen[key] = student["sheet"]
    if duplicates:
        raise WorkbookError(f"Nama siswa duplikat: {', '.join(duplicates)}.")

    total_values = sum(len(s["values"]) for s in students)
    expected_values = len(students) * len(EXPECTED_SUBJECTS) * len(EXPECTED_LEVELS)
    if total_values != expected_values:
        raise WorkbookError(f"Jumlah nilai {total_values}, diharapkan {expected_values}.")

    return {
        "workbook": str(path),
        "sheets": list(EXPECTED_SHEETS),
        "subjects": list(EXPECTED_SUBJECTS),
        "levels": list(EXPECTED_LEVELS),
        "students": students,
        "totals": {
            "students": len(students),
            "values": total_values,
            "per_sheet": per_sheet,
            "names_with_stray_whitespace": [
                s["nama"] for s in students if s["nama_ada_spasi_liar"]
            ],
        },
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("workbook", type=Path, help="Path ke Rekap_Nilai_6A_6B_6C.xlsx")
    parser.add_argument("--json", type=Path, default=None, help="Tulis JSON ke file ini (default: stdout)")
    args = parser.parse_args(argv)

    try:
        data = read_workbook(args.workbook)
    except WorkbookError as exc:
        print(f"VALIDASI WORKBOOK GAGAL: {exc}", file=sys.stderr)
        return 2

    payload = json.dumps(data, ensure_ascii=False, indent=1)
    if args.json:
        args.json.write_text(payload, encoding="utf-8")
        totals = data["totals"]
        print(
            f"ok: {totals['students']} siswa "
            f"({totals['per_sheet']}) -> {args.json} ({len(payload)} byte)",
            file=sys.stderr,
        )
    else:
        print(payload)
    return 0


if __name__ == "__main__":
    sys.exit(main())
