#!/usr/bin/env bash
# Arranque seguro del proyecto distributed-three-tier.
# Revisa que galera1 pueda arrancar como bootstrap, levanta todo
# y espera a que el cluster Galera tenga 3 nodos.
set -u

cd "$(dirname "$0")" || exit 1

if ! docker info >/dev/null 2>&1; then
  echo "Docker no esta corriendo. Abre Docker Desktop y vuelve a intentar."
  exit 1
fi

echo "==> 1/3 Revisando grastate.dat de galera1..."
state=$(docker compose run --rm --no-deps --entrypoint cat galera1 \
  /bitnami/mariadb/data/grastate.dat 2>/dev/null)
echo "$state"

if echo "$state" | grep -q "safe_to_bootstrap: 0"; then
  echo
  echo "galera1 tiene safe_to_bootstrap: 0 (probable apagado sucio)."
  echo "NO arranco para no arriesgar datos. Haz la recuperacion:"
  echo "  1. docker compose down   (sin -v)"
  echo "  2. Revisa los grastate.dat y usa --wsrep-recover en los 3 nodos"
  echo "  3. Arranca desde el nodo con el seqno mas alto"
  exit 1
fi

echo
echo "==> 2/3 Levantando el proyecto..."
docker compose up -d || { echo "Fallo docker compose up."; exit 1; }

echo
echo "==> 3/3 Esperando a que el cluster Galera tenga 3 nodos (max 3 min)..."
size=""
for i in $(seq 1 36); do
  size=$(docker compose exec -T galera1 sh -c \
    'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -N -e "SHOW STATUS LIKE '"'"'wsrep_cluster_size'"'"';"' \
    2>/dev/null | awk '{print $2}')
  if [ "${size:-0}" = "3" ]; then
    break
  fi
  echo "    cluster_size=${size:-?} (intento $i/36)"
  sleep 5
done

echo
docker compose ps --format "table {{.Name}}\t{{.Status}}\t{{.Ports}}"
echo

if [ "${size:-0}" = "3" ]; then
  echo "OK: cluster Galera con 3 nodos."
  echo "  Tienda: http://localhost"
  echo "  Nagios: http://localhost:8088"
else
  echo "AVISO: el cluster no llego a 3 nodos. Revisa:"
  echo "  docker compose logs --tail 50 galera1 galera2 galera3"
  exit 1
fi
