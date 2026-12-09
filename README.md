# Odoo Docker Template

Plantilla para levantar en local **Odoo + PostgreSQL** con Docker, para cualquier versión entre la **15 y la 20**, y probar el código de un repositorio de módulos.

- Un único `docker-compose.yml` común; cada versión solo cambia su archivo `versions/<versión>.env`.
- Cada versión tiene su **propio PostgreSQL** (la versión que le corresponde), sus propios contenedores y volúmenes, y sus propios puertos. Puedes tener varias versiones levantadas a la vez.
- Las imágenes se descargan una vez por versión y las comparten todos los repositorios de esa versión.
- El script detecta la versión de Odoo leyendo los `__manifest__.py` del repositorio.

## Requisitos

- Docker Desktop (o Docker Engine) con Docker Compose v2.
- Windows: PowerShell (`odoo.ps1`). Linux/macOS/Git Bash: `odoo.sh`.

## Versiones

| Odoo | PostgreSQL | Odoo en | PostgreSQL en | Mínimo oficial de PostgreSQL |
|------|-----------|---------|---------------|------------------------------|
| 15.0 | 13 | http://localhost:8015 | localhost:5415 | 12 |
| 16.0 | 14 | http://localhost:8016 | localhost:5416 | 12 |
| 17.0 | 15 | http://localhost:8017 | localhost:5417 | 12 |
| 18.0 | 16 | http://localhost:8018 | localhost:5418 | 12 |
| 19.0 | 16 | http://localhost:8019 | localhost:5419 | 13 |
| 20.0 | 16 | http://localhost:8020 | localhost:5420 | 16 |

Odoo solo publica la versión mínima de PostgreSQL ([documentación de instalación](https://www.odoo.com/documentation/20.0/administration/on_premise/source.html)). La versión elegida para cada una es un punto intermedio por encima del mínimo. En la 19 y la 20 se usa la 16 porque las funciones de IA necesitan `pgvector` (PostgreSQL 15 o superior).

> Las imágenes oficiales `odoo:15.0`, `odoo:16.0` y `odoo:17.0` siguen pudiéndose descargar, pero ya no se mantienen en Docker Hub (solo 18, 19 y 20). Para pruebas en local sirven sin problema.

Para cambiar una pareja, edita `versions/<versión>.env`.

## Uso rápido

Desde la carpeta de tu repositorio de módulos:

```powershell
# Windows
C:\ruta\a\202612_OdooDockerTemplate\odoo.ps1 up
```

```bash
# Linux / macOS / Git Bash
/ruta/a/202612_OdooDockerTemplate/odoo.sh up
```

El script:

1. Usa la carpeta actual como carpeta de addons (se monta en `/mnt/extra-addons`).
2. Detecta la versión buscando `"version": "17.0.x.y.z"` en los `__manifest__.py`.
3. Levanta PostgreSQL y Odoo con el nombre de proyecto `odoo<versión>` y te muestra la URL.

Después abre la URL y crea una base de datos desde el gestor de bases de datos de Odoo (contraseña maestra: `admin`).

> Consejo: añade la carpeta de la plantilla al `PATH` para escribir solo `odoo.ps1 up` / `odoo.sh up`.

### Indicando versión y carpeta

```powershell
.\odoo.ps1 up -Version 16 -Addons C:\GitRepos\mi-repo
```

```bash
./odoo.sh up -v 16 -a ~/GitRepos/mi-repo
```

Si lo lanzas desde la propia carpeta de la plantilla sin `-Addons`, se monta la carpeta `addons/` vacía de la plantilla.

### Repositorios que son un único módulo

Si la carpeta de addons tiene un `__manifest__.py` en la raíz, el script la trata como **un módulo** y la monta como subcarpeta con su nombre técnico:

```powershell
# Desde la carpeta del repositorio
C:\ruta\a\202612_OdooDockerTemplate\odoo.ps1 up -ModuleName school
C:\ruta\a\202612_OdooDockerTemplate\odoo.ps1 install -ModuleName school -Database prueba
```

```bash
/ruta/a/202612_OdooDockerTemplate/odoo.sh up -n school
/ruta/a/202612_OdooDockerTemplate/odoo.sh install -n school -d prueba
```

- `-ModuleName` / `-n`: nombre técnico del módulo. Si no lo indicas, se usa **el nombre de la carpeta** y el script te avisa (`La carpeta es un módulo: se monta como '...'`). Indícalo siempre que la carpeta del repositorio no se llame igual que el módulo (p. ej. `SGE_P1_Odoo_modul_school` → `school`).
- `install` / `update`: si no pasas `-Module` / `-m`, usan ese mismo módulo.
- Pasa siempre el mismo `-ModuleName` en todos los comandos: si cambia, `up` recrea el contenedor con otro montaje y Odoo verá un módulo distinto.
- Al arrancar, el script muestra el montaje: `addons: C:\...\SGE_P1_Odoo_modul_school -> /mnt/extra-addons/school`.

#### Por qué hace falta

Odoo busca módulos en las **subcarpetas** de su `addons_path` (`/mnt/extra-addons`), y el **nombre técnico** del módulo es el nombre de su carpeta. Eso encaja con los repositorios que contienen varios módulos:

```
mi-repo/                    →  /mnt/extra-addons/
├── modulo_a/                    ├── modulo_a/   ✔
└── modulo_b/                    └── modulo_b/   ✔
```

Pero no con los repositorios que **son** un módulo (con el `__manifest__.py` en la raíz):

```
SGE_P1_Odoo_modul_school/   →  /mnt/extra-addons/
├── __manifest__.py              ├── __manifest__.py   ✘ Odoo no lo ve
└── models/                      └── models/
```

#### Cómo funciona

El destino del montaje dentro del contenedor es la variable `ADDONS_TARGET`:

| `ADDONS_TARGET` | Cuándo | Resultado en el contenedor |
|-----------------|--------|----------------------------|
| `/mnt/extra-addons` (por defecto) | Carpeta que contiene módulos | `/mnt/extra-addons/<cada módulo>` |
| `/mnt/extra-addons/<nombre>` | Carpeta que es un módulo | `/mnt/extra-addons/school/__manifest__.py` ✔ |

Así no hace falta copiar el módulo, crear enlaces ni worktrees: sigues editando en tu repositorio y Docker crea la carpeta `school` solo dentro del contenedor.

- `docker-compose.yml` monta `${ADDONS_PATH}` en `${ADDONS_TARGET:-/mnt/extra-addons}`.
- `odoo.ps1` / `odoo.sh` definen las dos variables antes de llamar a `docker compose`: si hay `__manifest__.py` en la raíz, `ADDONS_TARGET=/mnt/extra-addons/<ModuleName>`; si no, `/mnt/extra-addons`.
- `<nombre>` tiene que ser el **nombre técnico** del módulo (el que usan los ids XML, `school.xxx`). No se puede sacar del manifest, porque su `'name'` es solo la etiqueta visible; por eso se pide con `-ModuleName`.

#### A tener en cuenta

- **Un repositorio de un único módulo cada vez por versión.** Si lanzas `up` desde otro repositorio con la misma versión, el contenedor de Odoo se recrea con el nuevo montaje (las bases de datos se conservan). Si necesitas varios módulos a la vez, ponlos como subcarpetas de una misma carpeta y pásala con `-Addons`.
- **Detección de versión:** solo funciona si el manifest usa el formato de Odoo, `'version': '18.0.x.y.z'`. Con una versión libre como `'3.0'`, indica la versión con `-Version` / `-v`.
- Los enlaces simbólicos o *junctions* de Windows no sirven como alternativa: Docker Desktop monta la carpeta en Linux, donde una ruta `C:\...` no existe.

## Uso desde WSL

Si tus repositorios están dentro de WSL, clona allí la plantilla **una sola vez**, junto a ellos, y usa `odoo.sh`:

```
~/gitrepos/
├── 202612_OdooDockerTemplate/   ← la plantilla
├── cliente-a-odoo16/            ← tus repositorios de Odoo
└── cliente-b-odoo17/
```

```bash
# Una sola vez
cd ~/gitrepos
git clone https://github.com/sarapratsm/202612_OdooDockerTemplate.git

# Cada vez que quieras probar un repositorio
cd ~/gitrepos/cliente-b-odoo17
../202612_OdooDockerTemplate/odoo.sh up      # detecta la 17 → http://localhost:8017
```

El script monta como addons **la carpeta desde la que lo lanzas**, así que la plantilla puede estar en cualquier sitio.

Para no escribir la ruta cada vez, crea un alias:

```bash
echo 'alias odoo="$HOME/gitrepos/202612_OdooDockerTemplate/odoo.sh"' >> ~/.bashrc
source ~/.bashrc

# Desde cualquier repositorio
odoo up
odoo logs
odoo update -d prueba -m mi_modulo
```

**Requisitos:** Docker tiene que funcionar desde la terminal de WSL (`docker compose version`). Con Docker Desktop, activa tu distro en *Settings → Resources → WSL Integration*. También vale Docker instalado directamente dentro de WSL.

**Ventajas frente a usar carpetas de Windows:**

- Montar carpetas de WSL es mucho más rápido que montar carpetas de `C:\`, y Odoo carga los módulos antes.
- Los cambios de archivos llegan al contenedor, así que funciona la recarga automática de Python: pon `ODOO_DEV=all` en `versions/<versión>.env` y Odoo se reiniciará solo al guardar un `.py`.

> No mezcles los dos lados: usa `odoo.sh` con repositorios de WSL y `odoo.ps1` con repositorios de Windows. Lanzar `odoo.ps1` sobre `\\wsl$\...` u `odoo.sh` sobre `/mnt/c/...` funciona, pero pierdes la velocidad.

## Comandos

| Comando | PowerShell | Bash | Qué hace |
|---------|------------|------|----------|
| `up` | `odoo.ps1 up` | `odoo.sh up` | Crea/arranca los contenedores |
| `down` | `odoo.ps1 down` | `odoo.sh down` | Para y borra los contenedores (los datos se conservan) |
| `stop` | `odoo.ps1 stop` | `odoo.sh stop` | Para los contenedores |
| `restart` | `odoo.ps1 restart` | `odoo.sh restart` | Reinicia Odoo (p. ej. tras cambiar Python) |
| `logs` | `odoo.ps1 logs` | `odoo.sh logs` | Log de Odoo en directo |
| `ps` | `odoo.ps1 ps` | `odoo.sh ps` | Estado de los contenedores |
| `install` | `odoo.ps1 install -Database prueba -Module mi_mod` | `odoo.sh install -d prueba -m mi_mod` | Instala módulos (separados por comas) |
| `update` | `odoo.ps1 update -Database prueba -Module mi_mod` | `odoo.sh update -d prueba -m mi_mod` | Actualiza módulos |
| `shell` | `odoo.ps1 shell -Database prueba` | `odoo.sh shell -d prueba` | Abre `odoo shell` |
| `psql` | `odoo.ps1 psql -Database prueba` | `odoo.sh psql -d prueba` | Abre `psql` |
| `destroy` | `odoo.ps1 destroy` | `odoo.sh destroy` | **Borra contenedores y datos** (bases de datos y filestore) de esa versión; pide confirmación |

Todos aceptan `-Version`/`-v` y `-Addons`/`-a`; si no se indican, se detectan como en `up`. En repositorios que son un único módulo, también `-ModuleName`/`-n` (ver [Repositorios que son un único módulo](#repositorios-que-son-un-único-módulo)).

## Conectarse a PostgreSQL desde fuera

Con DBeaver, pgAdmin, etc.: `localhost`, puerto `54<versión>` (p. ej. `5417`), usuario `odoo`, contraseña `odoo`.

## Modo desarrollo

Por defecto Odoo arranca con `--dev=xml,qweb`: las vistas XML y las plantillas QWeb se leen del disco, así que basta con recargar el navegador. Los cambios en Python necesitan `restart` (y `update` si cambian campos o datos).

Para cambiarlo, edita `ODOO_DEV` en `versions/<versión>.env` (por ejemplo `ODOO_DEV=all`). La recarga automática de Python (`reload`) suele no funcionar con carpetas de Windows montadas en Docker, porque los cambios de archivos no llegan al contenedor.

## Estructura

```
202612_OdooDockerTemplate/
├── docker-compose.yml   # Plantilla común (Odoo + PostgreSQL)
├── config/odoo.conf     # Configuración de Odoo común (solo local)
├── versions/            # Una "plantilla" por versión: 15.env ... 20.env
├── addons/              # Carpeta vacía por defecto
├── odoo.ps1             # Script para Windows
└── odoo.sh              # Script para Linux / macOS / Git Bash
```

## Cosas a tener en cuenta

- **Dos repositorios de la misma versión comparten contenedores y bases de datos** (proyecto `odoo17`, por ejemplo). Al hacer `up` desde otro repositorio, Odoo se recrea montando la nueva carpeta; las bases de datos siguen ahí. Usa una base de datos distinta por repositorio.
- **Dependencias de Python extra**: si un módulo necesita librerías que no trae la imagen, crea un `Dockerfile` (`FROM odoo:17.0` + `RUN pip install ...`) y cambia `image:` por `build:` en el compose (o en un `docker-compose.override.yml`).
- **Enterprise u otros repositorios de addons**: añade otro volumen (p. ej. `/mnt/enterprise`) en el compose y su ruta a `addons_path` en `config/odoo.conf`.
- Las credenciales (`odoo/odoo`, contraseña maestra `admin`) son solo para uso local. No uses esta plantilla en servidores.
