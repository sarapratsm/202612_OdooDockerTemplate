#!/usr/bin/env bash
# Levanta y gestiona Odoo + PostgreSQL en local para la versión que toque.
#
#   ./odoo.sh up                                  # desde un repo: detecta versión y usa la carpeta actual
#   ./odoo.sh up -v 17 -a ~/repos/mi-repo
#   ./odoo.sh update -v 17 -d pruebas -m mi_modulo
#   ./odoo.sh up -v 18 -n school                  # repo que es un único módulo
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Uso: odoo.sh <comando> [-v versión] [-a carpeta_addons] [-d base_de_datos] [-m modulos] [-n nombre_modulo]

Comandos:
  up        Crea/arranca los contenedores
  down      Para y borra los contenedores (los datos se conservan)
  stop      Para los contenedores
  restart   Reinicia Odoo
  logs      Muestra el log de Odoo en directo
  ps        Estado de los contenedores
  shell     Abre "odoo shell" (-d)
  install   Instala módulos (-d -m a,b)
  update    Actualiza módulos (-d -m a,b)
  psql      Abre psql (-d opcional)
  destroy   Borra contenedores Y DATOS (bases de datos y filestore) de esa versión

Repositorio que es un único módulo (__manifest__.py en la raíz):
  -n <nombre>  nombre técnico con el que se monta (por defecto, el de la carpeta).
               install/update lo usan si no se indica -m.
EOF
}

CMD="${1:-help}"; shift || true
VERSION=""; ADDONS=""; DB=""; MODULE=""; MODULE_NAME=""
while getopts "v:a:d:m:n:" opt; do
  case $opt in
    v) VERSION="$OPTARG" ;;
    a) ADDONS="$OPTARG" ;;
    d) DB="$OPTARG" ;;
    m) MODULE="$OPTARG" ;;
    n) MODULE_NAME="$OPTARG" ;;
    *) usage; exit 1 ;;
  esac
done

[[ "$CMD" == "help" || "$CMD" == "-h" ]] && { usage; exit 0; }

if [[ -z "$ADDONS" ]]; then
  if [[ "$(pwd)" == "$ROOT" ]]; then ADDONS="$ROOT/addons"; else ADDONS="$(pwd)"; fi
fi
ADDONS="$(cd "$ADDONS" && pwd)"

if [[ -z "$VERSION" ]]; then
  VERSION="$(find "$ADDONS" -maxdepth 3 -name '__manifest__.py' -exec grep -hoE "['\"]version['\"]\s*:\s*['\"][0-9]{2}\.0\." {} + 2>/dev/null \
             | grep -oE "[0-9]{2}\.0\.$" | head -1 | cut -d. -f1 || true)"
  [[ -z "$VERSION" ]] && { echo "No he podido detectar la versión de Odoo en '$ADDONS'. Indícala con -v." >&2; exit 1; }
  echo "Versión detectada: $VERSION.0"
fi

ENV_FILE="$ROOT/versions/$VERSION.env"
[[ -f "$ENV_FILE" ]] || { echo "No existe $ENV_FILE" >&2; exit 1; }

export ADDONS_PATH="$ADDONS"

# Destino del montaje dentro del contenedor (lo usa docker-compose.yml):
#   - $ADDONS contiene módulos               -> /mnt/extra-addons
#   - $ADDONS ES un módulo (__manifest__.py) -> /mnt/extra-addons/<nombre técnico>
# Odoo solo ve módulos en subcarpetas de addons_path, y el nombre técnico es el de la
# carpeta (lo usan los ids XML: school.xxx). Ver "Repositorios que son un único módulo" en el README.
if [[ -f "$ADDONS/__manifest__.py" ]]; then
  if [[ -z "$MODULE_NAME" ]]; then
    MODULE_NAME="$(basename "$ADDONS")"
    echo "La carpeta es un módulo: se monta como '$MODULE_NAME' (cámbialo con -n)."
  fi
  export ADDONS_TARGET="/mnt/extra-addons/$MODULE_NAME"
  if [[ -z "$MODULE" ]]; then MODULE="$MODULE_NAME"; fi
else
  export ADDONS_TARGET="/mnt/extra-addons"
fi
compose() {
  docker compose --project-directory "$ROOT" -f "$ROOT/docker-compose.yml" \
    --env-file "$ENV_FILE" -p "odoo$VERSION" "$@"
}
need() { [[ -n "$1" ]] || { echo "Este comando necesita $2" >&2; exit 1; }; }

PORT="$(grep -E '^ODOO_PORT=' "$ENV_FILE" | cut -d= -f2)"
PG_PORT="$(grep -E '^PG_PORT=' "$ENV_FILE" | cut -d= -f2)"

case "$CMD" in
  up)
    compose up -d
    echo
    echo "Odoo $VERSION.0 -> http://localhost:$PORT   (addons: $ADDONS -> $ADDONS_TARGET)"
    echo "PostgreSQL     -> localhost:$PG_PORT  usuario/clave: odoo/odoo"
    ;;
  down)    compose down ;;
  stop)    compose stop ;;
  restart) compose restart odoo ;;
  logs)    compose logs -f --tail 200 odoo ;;
  ps)      compose ps ;;
  shell)   need "$DB" "-d"; compose exec odoo odoo shell -d "$DB" --no-http ;;
  install) need "$DB" "-d"; need "$MODULE" "-m"
           compose exec odoo odoo -d "$DB" -i "$MODULE" --stop-after-init --no-http ;;
  update)  need "$DB" "-d"; need "$MODULE" "-m"
           compose exec odoo odoo -d "$DB" -u "$MODULE" --stop-after-init --no-http ;;
  psql)    compose exec db psql -U odoo -d "${DB:-postgres}" ;;
  destroy)
    read -r -p "Se borrarán TODAS las bases de datos y el filestore de Odoo $VERSION. Escribe '$VERSION' para confirmar: " answer
    if [[ "$answer" == "$VERSION" ]]; then compose down -v; else echo "Cancelado."; fi
    ;;
  *) usage; exit 1 ;;
esac
