#!/usr/bin/env bash
# Apagado ordenado del proyecto distributed-three-tier.
# Orden: frontends/apps -> galera3 -> galera2 -> galera1 -> resto.
# galera1 cae al final, asi que queda con safe_to_bootstrap: 1.
set -u

cd "$(dirname "$0")" || exit 1

echo "==> 1/4 Parando capa web, aplicacion, balanceadores y Nagios..."
docker compose stop \
  nagios \
  presentation-entry \
  presentation-keepalived-master presentation-keepalived-backup \
  presentation-lb-master presentation-lb-backup \
  web1 web2 web3 \
  application-keepalived-master application-keepalived-backup \
  application-lb-master application-lb-backup \
  app1 app2 app3

echo "==> 2/4 Parando Galera de uno en uno (galera3 -> galera2 -> galera1)..."
for n in galera3 galera2 galera1; do
  echo "    - $n"
  docker compose stop -t 60 "$n"
done

echo "==> 3/4 Parando el resto (mongodb, redis, etc.)..."
docker compose stop

echo "==> 4/4 Verificando el estado guardado de galera1..."
state=$(docker compose run --rm --no-deps --entrypoint cat galera1 \
  /bitnami/mariadb/data/grastate.dat 2>/dev/null)
echo "$state"

if echo "$state" | grep -q "safe_to_bootstrap: 1"; then
  echo
  echo "OK: apagado limpio. Ya puedes cerrar Docker Desktop."
else
  echo
  echo "AVISO: galera1 no quedo con safe_to_bootstrap: 1."
  echo "Antes de arrancar, revisa los grastate.dat de los tres nodos."
  exit 1
fi
