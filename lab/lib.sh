#!/usr/bin/env bash
# lab/lib.sh - funciones comunes del laboratorio de pruebas.
# No se ejecuta solo: lo cargan los demas scripts con "source".

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$LAB_DIR/.." && pwd)"
RESULTS_DIR="$LAB_DIR/results"
mkdir -p "$RESULTS_DIR"
[ -f "$RESULTS_DIR/.gitignore" ] || printf '*\n!.gitignore\n' > "$RESULTS_DIR/.gitignore"

# Git Bash (Windows) convierte rutas como /bitnami/... en C:/Program Files/Git/...
# Estas dos variables lo evitan.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

PROJECT="${COMPOSE_PROJECT_NAME:-distributed-three-tier}"
NET_EDGE="${PROJECT}_edge"
NET_APP="${PROJECT}_application"
NET_DB="${PROJECT}_database"
BASE_URL="${BASE_URL:-http://localhost}"
TOOLS_IMAGE="lab-tools"
JMETER_IMAGE="justb4/jmeter:5.5"

# Ruta de lab/ tal como la entiende Docker al montar volumenes.
# En Git Bash hay que usar el formato C:/Users/... (pwd -W); en Linux y Mac no existe.
if (cd "$LAB_DIR" && pwd -W) >/dev/null 2>&1; then
  LAB_DIR_HOST="$(cd "$LAB_DIR" && pwd -W)"
else
  LAB_DIR_HOST="$LAB_DIR"
fi

dc()    { (cd "$REPO_DIR" && docker compose "$@"); }
ts()    { date +%Y%m%d-%H%M%S; }
clock() { date +%H:%M:%S; }
say()   { printf '[%s] %s\n' "$(clock)" "$*"; }

# Servicio de Keepalived que comparte la red de cada balanceador HAProxy.
keepalived_for() {
  case "$1" in
    presentation-lb-master) echo presentation-keepalived-master ;;
    presentation-lb-backup) echo presentation-keepalived-backup ;;
    application-lb-master)  echo application-keepalived-master ;;
    application-lb-backup)  echo application-keepalived-backup ;;
    *) echo "" ;;
  esac
}

# Inyecta una falla en un servicio: stop | kill | pause
inject() {
  local action="$1" svc="$2"
  case "$action" in
    stop)  dc stop -t 30 "$svc" >/dev/null 2>&1 ;;
    kill)  dc kill "$svc" >/dev/null 2>&1 ;;
    pause) dc pause "$svc" >/dev/null 2>&1 ;;
    *) echo "accion desconocida: $action" >&2; return 1 ;;
  esac
}

# Recupera el servicio. Si es un HAProxy, tambien reinicia su Keepalived: comparte la
# red del HAProxy y, si el HAProxy se detuvo, se queda pegado a la red anterior.
recover() {
  local action="$1" svc="$2" ka
  case "$action" in
    stop|kill)
      if [ "$svc" = galera1 ]; then
        # galera1 esta fijado como nodo de arranque del cluster y no puede reincorporarse
        # a un cluster vivo; se levanta como nodo normal con lab/galera1-rejoin.yml.
        (cd "$REPO_DIR" && docker compose -f docker-compose.yml -f docker-compose.override.yml \
           -f lab/galera1-rejoin.yml up -d --no-deps galera1) >/dev/null 2>&1
      else
        # "up -d --no-deps" crea o arranca el servicio sin tocar sus dependencias (con
        # "start" a secas, un contenedor matado con kill no siempre volvia a levantar).
        dc up -d --no-deps "$svc" >/dev/null 2>&1
      fi ;;
    pause)     dc unpause "$svc" >/dev/null 2>&1 ;;
  esac
  # Comprobar que de verdad volvio; si no, reintentar hasta 3 veces.
  if [ "$action" != pause ] && [ "$svc" != galera1 ]; then
    local i
    for i in 1 2 3; do
      dc ps --services --status running 2>/dev/null | tr -d '\r' | grep -qx "$svc" && break
      sleep 3; dc up -d --no-deps "$svc" >/dev/null 2>&1
    done
  fi
  ka="$(keepalived_for "$svc")"
  if [ -n "$ka" ] && [ "$action" != pause ]; then
    # Recrear (no solo reiniciar): un simple restart deja a Keepalived en bucle
    # con "daemon is already running" porque queda pegado a la red anterior.
    dc up -d --force-recreate --no-deps "$ka" >/dev/null 2>&1
  fi
}

# Tras recuperar un nodo Galera, ProxySQL puede dejarlo SHUNNED en el grupo de escritura
# (casi no recibe trafico que lo vuelva a probar). Recargar la lista lo corrige.
proxysql_refresh() {
  printf '%s\n' "LOAD MYSQL SERVERS TO RUNTIME;" | dc exec -T proxysql mysql -h127.0.0.1 -P6032 -uadmin -padmin >/dev/null 2>&1 </dev/null || true
}

# Simula "HAProxy colgado pero contenedor vivo": hace que el script de chequeo falle.
inject_checkfail() {
  local ka; ka="$(keepalived_for "$1")"
  dc exec -T "$ka" sh -c "printf '\nexit 1\n' >> /usr/local/bin/check-haproxy.sh" >/dev/null 2>&1
}
recover_checkfail() {
  local ka; ka="$(keepalived_for "$1")"
  dc exec -T "$ka" sh -c "sed -i '/^exit 1\$/d' /usr/local/bin/check-haproxy.sh" >/dev/null 2>&1
}

# Dice cual balanceador tiene la IP virtual: devuelve master, backup o ninguno.
vip_holder() {  # presentation | application
  local tier="$1" vip
  [ "$tier" = presentation ] && vip=172.30.0.250 || vip=172.31.0.250
  for role in master backup; do
    if dc exec -T "${tier}-lb-${role}" ip -4 addr show </dev/null 2>/dev/null | grep -q "$vip"; then
      echo "$role"; return 0
    fi
  done
  echo "ninguno"
}

# Ejecuta SQL en un nodo Galera. Uso: galera_sql "SELECT 1;" [galera2]
galera_sql() {
  printf '%s\n' "$1" | dc exec -T "${2:-galera1}" sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -N' 2>/dev/null | tr -d '\r'
}

# Ejecuta JavaScript de mongosh en mongo1 (usuario administrador del contenedor).
mongo_js() {
  printf '%s\n' "$1" | dc exec -T "${2:-mongo1}" sh -c 'mongosh --quiet -u "$MONGO_INITDB_ROOT_USERNAME" -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin' 2>/dev/null | tr -d '\r'
}

# Ejecuta SQL en la interfaz de administracion de ProxySQL.
proxysql_sql() {
  printf '%s\n' "$1" | dc exec -T proxysql mysql -h127.0.0.1 -P6032 -uadmin -padmin 2>/dev/null | tr -d '\r'
}
