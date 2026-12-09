#!/usr/bin/env python3
"""Concatena los .sql de SGH_NEW_TRANS en orden de instalación nueva QA."""
from __future__ import annotations

import os
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INFRA = ROOT / "SGH.Infrastructure"
OUT = ROOT / "Respaldo querys" / "20261120" / "QA_HOTELDB_instalacion_nueva.sql"
LEGACY_NAME = ROOT / "Respaldo querys" / "20261120" / "EJecucionScript.sql"

ORDER: list[tuple[str, str]] = [
    ("Login + columnas Usuarios", "Cuenta/Persistence/001_sp_login.sql"),
    ("Menú", "Navegacion/Persistence/001_sp_menu.sql"),
    ("Censo", "Censo/Persistence/001_sp_censo.sql"),
    ("Reserva (base)", "Reserva/Persistence/001_sp_reserva.sql"),
    ("Reserva anular", "Reserva/Persistence/003_sp_reserva_anular.sql"),
    ("Reserva reversar movimiento", "Reserva/Persistence/004_sp_reserva_reversar_movimiento.sql"),
    ("Habitación DDL CU-HAB", "Habitacion/Persistence/002_hotldb_cu_hab_extension.sql"),
    ("Baño/cama SP", "Habitacion/Persistence/003_sp_bano_cama.sql"),
    ("Tipo cama DDL", "Habitacion/Persistence/005_hotldb_tipo_cama_inventario.sql"),
    ("Tipo cama SP", "Habitacion/Persistence/006_sp_tipo_cama_inventario.sql"),
    ("Resolver habitación por nombre", "Habitacion/Persistence/007_sp_habitacion_resolver_nombre.sql"),
    ("Habitación CRUD", "Habitacion/Persistence/001_sp_habitacion.sql"),
    ("Banos isactive (datos)", "Habitacion/Persistence/004_banos_isactive_estado.sql"),
    ("Solicitud base", "Solicitud/Persistence/001_sp_solicitud.sql"),
    ("Solicitud pasajeros", "Solicitud/Persistence/002_sp_pasajeros_solicitud.sql"),
    ("Solicitud guardar pasajero", "Solicitud/Persistence/003_sp_guardar_pasajero.sql"),
    ("Solicitud habitaciones", "Solicitud/Persistence/005_sp_habitaciones_solicitud.sql"),
    ("Solicitud generar reservas", "Solicitud/Persistence/004_sp_generar_reservas.sql"),
    ("Solicitud importación período", "Solicitud/Persistence/007_sp_solicitud_asegurar_periodo.sql"),
    ("Reserva finalizar checkout", "Solicitud/Persistence/008_sp_reserva_finalizar_checkout.sql"),
    ("Solicitud carga masiva", "Solicitud/Persistence/006_sp_cargar_pasajero.sql"),
    ("Solicitud listado (parche; idempotente)", "Solicitud/Persistence/009_sp_solicitud_buscar_listado.sql"),
    ("Menú habitación/baño", "Navegacion/Persistence/002_menu_config_habitacion_bano.sql"),
    ("MenusPerfil habitación/baño", "Navegacion/Persistence/003_menusperfil_habitacion_bano_por_perfil.sql"),
    ("Menú tipos de cama", "Navegacion/Persistence/004_menu_config_tipos_cama.sql"),
    ("MenusPerfil tipos de cama", "Navegacion/Persistence/005_menusperfil_tipos_cama_por_perfil.sql"),
]


def main() -> None:
    header = f"""/*
================================================================================
  HOTELDB — un solo script para QA (instalación nueva, sin scripts previos)
================================================================================
  Generado: {date.today().isoformat()}
  Código publicado: repositorio SGH_NEW_TRANS (transitorio QA)
  Fuente de verdad desarrollo: NestorCarvacho/NewRest_PORT

  Ejecutar en SSMS o sqlcmd contra la base HOTELDB de QA.
  Orden: NewRest_PORT Docs/datos/hoteldb-scripts-orden-ejecucion.md
================================================================================
*/
"""
    chunks = [header, "USE [HOTELDB];\nGO\n\n"]
    for label, rel in ORDER:
        path = INFRA / rel
        text = path.read_text(encoding="utf-8").strip()
        if not text:
            continue
        if not text.endswith("GO"):
            text = text + "\nGO"
        chunks.append(f"/* ----- {label} — {rel} ----- */\n")
        chunks.append(text + "\n\n")

    body = "".join(chunks)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(body, encoding="utf-8", newline="\n")
    LEGACY_NAME.write_text(body, encoding="utf-8", newline="\n")
    print(f"Escrito {OUT} ({len(body)} bytes)")


if __name__ == "__main__":
    main()