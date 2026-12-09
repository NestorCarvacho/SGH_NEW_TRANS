#!/usr/bin/env python3
"""Genera script QA reemplazando CREATE OR ALTER PROCEDURE por DROP + CREATE (SQL Server 2012+)."""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "Respaldo querys" / "20261120" / "QA_HOTELDB_instalacion_nueva.sql"
OUT = ROOT / "Respaldo querys" / "20261120" / "QA_HOTELDB_instalacion_nueva_compat.sql"

HEADER = """/*
  HOTELDB QA — instalación nueva (sin CREATE OR ALTER)
  Use este archivo si @@VERSION es anterior a SQL Server 2016 SP1 o si el script
  con CREATE OR ALTER falla con "Incorrect syntax near the keyword 'OR'".
  VERSION: 2026-12-09-compat-drop-create
*/
"""

RE_CREATE = re.compile(
    r"CREATE\s+OR\s+ALTER\s+PROCEDURE\s+(dbo\.\w+)",
    re.IGNORECASE,
)


def main() -> None:
    text = SRC.read_text(encoding="utf-8")
    if "VERSION: 2026-12-09-fix-GO-menu" not in text and "VERSION:" not in text:
        raise SystemExit(f"Fuente inesperada (falta VERSION): {SRC}")

    def repl(match: re.Match[str]) -> str:
        name = match.group(1)
        return (
            f"IF OBJECT_ID(N'{name}', N'P') IS NOT NULL\n"
            f"    DROP PROCEDURE {name};\n"
            f"GO\n"
            f"CREATE PROCEDURE {name}"
        )

    out = HEADER + RE_CREATE.sub(repl, text)
    OUT.write_text(out, encoding="utf-8", newline="\n")
    print(f"Escrito {OUT} ({len(out)} bytes), procedimientos: {len(RE_CREATE.findall(text))}")


if __name__ == "__main__":
    main()