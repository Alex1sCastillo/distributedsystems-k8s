#!/usr/bin/env bash
# Genera TODOS los secretos del cluster con contrasenas aleatorias y los cifra con SOPS + age.
# Uso (desde la raiz del repo):   GITHUB_TOKEN=ghp_xxx bash scripts/generate-secrets.sh
#   - Crea la llave age si no existe (~/.config/sops/age/keys.txt). NUNCA la subas a Git.
#   - Guarda las contrasenas en claro SOLO en tu laptop: ~/.config/store-lab/passwords.env
#   - Los archivos *.sops.yaml cifrados si se suben a Git (Flux los descifra dentro del cluster).
#   - Si un archivo ya esta cifrado no lo toca. Para regenerar todo: FORCE=1 bash scripts/generate-secrets.sh
set -euo pipefail

cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
for cmd in sops age-keygen openssl; do
  command -v "$cmd" >/dev/null || { echo "Falta el comando $cmd (instalalo con pacman)"; exit 1; }
done

AGE_KEY_FILE="${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}"
if [ ! -f "$AGE_KEY_FILE" ]; then
  mkdir -p "$(dirname "$AGE_KEY_FILE")"
  age-keygen -o "$AGE_KEY_FILE"
  chmod 600 "$AGE_KEY_FILE"
  echo ">> Llave age creada en $AGE_KEY_FILE (haz una copia de respaldo en un lugar seguro)"
fi
AGE_PUB="$(age-keygen -y "$AGE_KEY_FILE")"
sed -i "s#AGE_PUBLIC_KEY_PLACEHOLDER#$AGE_PUB#" .sops.yaml
grep -q "$AGE_PUB" .sops.yaml || { echo "!! .sops.yaml tiene otra llave publica. Revisalo."; exit 1; }
export SOPS_AGE_KEY_FILE="$AGE_KEY_FILE"

PASS_FILE="$HOME/.config/store-lab/passwords.env"
mkdir -p "$(dirname "$PASS_FILE")"
gen() { openssl rand -base64 32 | tr -dc 'A-Za-z0-9' | cut -c1-24; }
if [ ! -f "$PASS_FILE" ] || [ "${FORCE:-0}" = 1 ]; then
  cat > "$PASS_FILE" <<PASS
MARIADB_ROOT_PASSWORD=$(gen)
STORE_APP_DB_PASSWORD=$(gen)
STORE_MIGRATOR_DB_PASSWORD=$(gen)
MONITOR_DB_PASSWORD=$(gen)
PROXYSQL_ADMIN_PASSWORD=$(gen)
PROXYSQL_RADMIN_PASSWORD=$(gen)
MONGO_ADMIN_PASSWORD=$(gen)
MONGO_APP_PASSWORD=$(gen)
REDIS_PASSWORD=$(gen)
AMQP_API_PASSWORD=$(gen)
AMQP_WORKER_PASSWORD=$(gen)
GRAFANA_ADMIN_PASSWORD=$(gen)
STORE_ADMIN_API_PASSWORD=$(gen)
PASS
  chmod 600 "$PASS_FILE"
  echo ">> Contrasenas nuevas en $PASS_FILE"
fi
# shellcheck disable=SC1090
source "$PASS_FILE"

write_secret() { # $1 = archivo destino; el contenido llega por stdin
  local target="$1"
  if [ -f "$target" ] && grep -q '^sops:' "$target" && [ "${FORCE:-0}" != 1 ]; then
    echo "   ya cifrado, se conserva: $target"
    cat > /dev/null
    return
  fi
  mkdir -p "$(dirname "$target")"
  cat > "$target"
  sops --encrypt --in-place "$target"
  echo "   cifrado: $target"
}

ADMIN_HTPASSWD="admin:$(openssl passwd -apr1 "$STORE_ADMIN_API_PASSWORD")"

echo ">> MariaDB + ProxySQL"
write_secret deploy/platform/data/mariadb/secrets.sops.yaml <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: mariadb-credentials
type: Opaque
stringData:
  root-password: "$MARIADB_ROOT_PASSWORD"
  store-app-password: "$STORE_APP_DB_PASSWORD"
  store-migrator-password: "$STORE_MIGRATOR_DB_PASSWORD"
  monitor-password: "$MONITOR_DB_PASSWORD"
---
apiVersion: v1
kind: Secret
metadata:
  name: proxysql-config
type: Opaque
stringData:
  proxysql.cnf: |
    datadir="/var/lib/proxysql"
    admin_variables=
    {
      admin_credentials="admin:$PROXYSQL_ADMIN_PASSWORD;radmin:$PROXYSQL_RADMIN_PASSWORD"
      mysql_ifaces="0.0.0.0:6032"
    }
    mysql_variables=
    {
      threads=2
      max_connections=1024
      default_query_timeout=36000000
      interfaces="0.0.0.0:6033"
      default_schema="information_schema"
      server_version="11.4.0"
      connect_timeout_server=3000
      connect_retries_on_failure=10
      monitor_username="proxysql_monitor"
      monitor_password="$MONITOR_DB_PASSWORD"
      monitor_connect_interval=10000
      monitor_ping_interval=5000
      monitor_galera_healthcheck_interval=2000
      monitor_galera_healthcheck_timeout=800
      monitor_local_dns_cache_ttl=10000
      monitor_local_dns_cache_refresh_interval=5000
      ping_timeout_server=500
    }
    mysql_galera_hostgroups=
    (
      { writer_hostgroup=10 backup_writer_hostgroup=11 reader_hostgroup=20 offline_hostgroup=30 active=1 max_writers=1 writer_is_also_reader=2 max_transactions_behind=100 comment="store-galera" }
    )
    mysql_servers=
    (
      { address="store-galera-0.store-galera-internal.mariadb.svc.cluster.local" port=3306 hostgroup=10 weight=1000 max_connections=200 },
      { address="store-galera-1.store-galera-internal.mariadb.svc.cluster.local" port=3306 hostgroup=10 weight=900 max_connections=200 },
      { address="store-galera-2.store-galera-internal.mariadb.svc.cluster.local" port=3306 hostgroup=10 weight=800 max_connections=200 }
    )
    mysql_users=
    (
      { username="store_app" password="$STORE_APP_DB_PASSWORD" default_hostgroup=10 transaction_persistent=1 active=1 max_connections=500 }
    )
    mysql_query_rules=
    (
      { rule_id=100 active=1 match_digest="^SELECT.*FOR UPDATE" destination_hostgroup=10 apply=1 },
      { rule_id=200 active=1 match_digest="^SELECT" destination_hostgroup=20 apply=1 }
    )
YAML

echo ">> MongoDB"
write_secret deploy/platform/data/mongodb/secrets.sops.yaml <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: store-mongo-admin-password
type: Opaque
stringData:
  password: "$MONGO_ADMIN_PASSWORD"
---
apiVersion: v1
kind: Secret
metadata:
  name: store-mongo-app-password
type: Opaque
stringData:
  password: "$MONGO_APP_PASSWORD"
YAML

echo ">> Redis"
write_secret deploy/platform/data/redis/secrets.sops.yaml <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: redis-password
type: Opaque
stringData:
  password: "$REDIS_PASSWORD"
YAML

echo ">> RabbitMQ"
write_secret deploy/platform/queues/secrets.sops.yaml <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: rabbitmq-store-users
type: Opaque
stringData:
  api-password: "$AMQP_API_PASSWORD"
  worker-password: "$AMQP_WORKER_PASSWORD"
YAML

for env in dev prod; do
  echo ">> Aplicacion ($env)"
  write_secret "deploy/overlays/$env/store-secrets.sops.yaml" <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: store-secrets
type: Opaque
stringData:
  DB_PASSWORD: "$STORE_APP_DB_PASSWORD"
  DB_MIGRATOR_PASSWORD: "$STORE_MIGRATOR_DB_PASSWORD"
  MONGO_PASSWORD: "$MONGO_APP_PASSWORD"
  REDIS_PASSWORD: "$REDIS_PASSWORD"
  AMQP_API_PASSWORD: "$AMQP_API_PASSWORD"
  AMQP_WORKER_PASSWORD: "$AMQP_WORKER_PASSWORD"
---
apiVersion: v1
kind: Secret
metadata:
  name: admin-basic-auth
type: Opaque
stringData:
  users: "$ADMIN_HTPASSWD"
YAML
done

echo ">> Grafana"
write_secret deploy/platform/observability/secrets.sops.yaml <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: grafana-admin
type: Opaque
stringData:
  password: "$GRAFANA_ADMIN_PASSWORD"
YAML

echo ">> Token de GitHub para notificaciones de Flux"
if [ -n "${GITHUB_TOKEN:-}" ]; then
  write_secret deploy/platform/notifications/github-token.sops.yaml <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: github-token
type: Opaque
stringData:
  token: "$GITHUB_TOKEN"
YAML
else
  echo "!! GITHUB_TOKEN vacio: no se genero deploy/platform/notifications/github-token.sops.yaml"
  echo "   Vuelve a correr el script con GITHUB_TOKEN=... para crearlo."
fi

echo
echo "Listo. Comprueba que ningun archivo quedo sin cifrar:"
echo "   grep -L '^sops:' \$(git ls-files --others --cached --exclude-standard | grep '^deploy/.*\.sops\.yaml$')"
echo "Usuario de Grafana: admin   contrasena: \$GRAFANA_ADMIN_PASSWORD en $PASS_FILE"
echo "Usuario de /api/admin: admin   contrasena: \$STORE_ADMIN_API_PASSWORD en $PASS_FILE"
