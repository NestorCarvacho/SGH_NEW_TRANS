# Despliegue SQL QA — SGH_NEW_TRANS

## Archivo a ejecutar (uno solo)

**`QA_HOTELDB_instalacion_nueva.sql`** (copia equivalente: `EJecucionScript.sql`)

Si los procedimientos **no quedan creados** o SSMS muestra *Incorrect syntax near 'OR'* en cada lote, usar en su lugar:

**`QA_HOTELDB_instalacion_nueva_compat.sql`** (sustituye `CREATE OR ALTER` por `DROP` + `CREATE`, SQL Server 2012+).

Comprobar carga: **`QA_verificar_procedimientos.sql`** (`faltan` debe ser **0**).

- Base: **HOTELDB** de QA, partiendo de la base legado existente.
- Herramienta: **SSMS** o **sqlcmd** (el script usa `GO` en línea sola).
- Condición: **ningún** script de este release aplicado previamente en QA.

## Comparación NewRest_PORT vs SGH_NEW_TRANS

| Aspecto | [NewRest_PORT](https://github.com/NestorCarvacho/NewRest_PORT) | SGH_NEW_TRANS (este repo) |
|--------|----------------------------------------------------------------|---------------------------|
| Uso | Desarrollo continuo | Transitorio para publicar en QA hoy |
| Scripts SQL modulares | Todos bajo `SGH.Infrastructure/**/Persistence/` + deploys 010/011 | Mismo contenido **solo** para módulos del release (login, menú, censo, reserva, habitación CU-HAB, solicitud) |
| SGH 2.1 / 2.2 (Empresas, Listas, Campamentos, Seguridad admin, menús 006–018) | Sí | **No** — no va en el único script de QA de este release |
| Archivos `20261120_*.sql` en Infrastructure | No existen (son bundles del transitorio) | Consolidados en el script único |
| Parches incrementales `002_*`, `009_*` | Para QA que ya tenía `001` viejos | **No** hace falta por separado: el script único usa los `001` actuales (mismos bytes que NewRest_PORT donde comparten módulo) |

Los `.sql` compartidos entre ambos repos (por ejemplo `001_sp_login.sql`, `001_sp_solicitud.sql`) están **idénticos** a `main` de NewRest_PORT al momento de armar este paquete.

## Qué no ejecutar además

- `01_20261120_login_scripts.sql` … `06_20261120_solicitud_scripts.sql`: mismo alcance que el archivo único; ejecutarlos **y** el único duplicaría objetos (aunque muchos son idempotentes).
- `SGH.Infrastructure/Cuenta/Persistence/001_sp_login_borrador.sql`
- `Docs/datos/migracion/he_sp_sinonimos_desde_sp_legacy.sql` (solo puente temporal)
- Deploys `010_deploy_*` y `011_deploy_*` de NewRest_PORT (fuera de alcance QA transitorio)

## Si falló en `he_sp_menu_obtener_por_perfil` (errores en `@CampamentoId` / `OR`)

Versiones anteriores del script único no tenían `GO` tras `001_sp_menu.sql`, y SQL Server mezclaba el módulo **Censo** dentro del procedimiento de menú. Usar el script regenerado (con `GO` tras el menú) y:

```sql
-- Opcional: quitar el procedimiento mal creado antes de reintentar desde el lote de menú
DROP PROCEDURE IF EXISTS dbo.he_sp_menu_obtener_por_perfil;
GO
```

Luego ejecutar de nuevo desde el bloque **Menú** hasta el final (o el archivo completo: el login y DDL son idempotentes).

## Después del script

1. Revisar que el perfil operativo tenga ítems en `MenusPerfil` (los inserts de ejemplo usan `PerfilId = 1` y `68` en los scripts de navegación; ajustar si QA usa otros perfiles).
2. Publicar la aplicación desde **SGH_NEW_TRANS** apuntando a la misma HOTELDB.

## Conexión `SGH.Web` → HOTELDB QA

La app carga **solo** `SGH.Web/appsettings.json` (no `appsettings.Development.json`). La cadena va en:

`ConnectionStrings:Hoteldb`

Ejemplo (sustituir usuario/clave reales; mismo servidor que usás en SSMS):

En `appsettings.json` (sin commitear la clave; el repo no debe contener `Password=`):

```json
"Hoteldb": "Server=CLAWSDB004-QA;Database=HOTELDB;User Id=TU_USUARIO_SQL;Password=TU_CLAVE;TrustServerCertificate=True;Encrypt=True;Application Name=SGH.Web"
```

O dejar servidor/usuario en el archivo y definir en el equipo o IIS la variable **`ConnectionStrings__Hoteldb`** con la cadena completa (incluye `Password=`).

Si la instancia no es la predeterminada: `Server=CLAWSDB004-QA\\NOMBRE_INSTANCIA`. Si el puerto no es el predeterminado: `Server=CLAWSDB004-QA,1433`.

Al arrancar debe verse en log: `Cadena HOTELDB cargada — DataSource=CLAWSDB004-QA;InitialCatalog=HOTELDB`.

### Error 40 — «No se pudo abrir una conexión con SQL Server»

| Causa habitual | Qué hacer |
|----------------|-----------|
| Siguen los placeholders `SERVIDOR_QA`, `USUARIO`, `CLAVE` en `appsettings.json` | Reemplazar por valores reales; si quedan, la app **no arranca** con mensaje de configuración. |
| El **PC donde corre SGH.Web** no llega al servidor (sin VPN/red corporativa) | Conectar VPN; probar en el **mismo equipo** `Test-NetConnection CLAWSDB004-QA -Port 1433` (PowerShell) o abrir SSMS con la misma cadena. |
| Nombre de servidor distinto al de SSMS (instancia, coma-puerto, FQDN) | Copiar **exactamente** el valor de “Servidor” que funciona en SSMS al `Server=` de la cadena. |
| Publicado en IIS/Azure sin cadena | Variable de entorno `ConnectionStrings__Hoteldb` con la misma cadena. |

Si SSMS conecta desde tu PC pero la web no, pegá (sin contraseña) la línea de arranque `Cadena HOTELDB cargada` y el `Server=` que usás en SSMS.

## Regenerar el script único

Desde la raíz del repo:

```bash
python3 tools/generar-qa-hotldb-instalacion-nueva.py
```