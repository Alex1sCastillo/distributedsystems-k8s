#!/usr/bin/env bash
# lab/checks.sh - verificacion base (TEST-PLAN punto 1), antes de inyectar cualquier falla.
# Revisa contenedores, API, balanceo, IPs virtuales, Galera, ProxySQL, MongoDB, Redis y Nagios.
#
# Uso:   ./lab/checks.sh
# Salida: pantalla y lab/results/baseline-<fecha>.txt (sirve de evidencia para el reporte)

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
OUT="$RESULTS_DIR/baseline-$(ts).txt"
exec > >(tee "$OUT") 2>&1

PASS=0; FAIL=0
ok()    { echo "  [OK]     $*"; PASS=$((PASS + 1)); }
fail()  { echo "  [FALLA]  $*"; FAIL=$((FAIL + 1)); }
title() { echo; echo "== $* =="; }
env_val() { grep -E "^$1=" "$REPO_DIR/.env" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r'; }
trace_of() { curl -s -D - -o /dev/null -m 10 "$1" | grep -i '^x-request-trace:' | tr -d '\r' | cut -d' ' -f2-; }

echo "Verificacion base - $(date '+%Y-%m-%d %H:%M:%S')"

title "1. Contenedores"
EXPECTED="presentation-entry presentation-lb-master presentation-lb-backup presentation-keepalived-master presentation-keepalived-backup web1 web2 web3 application-lb-master application-lb-backup application-keepalived-master application-keepalived-backup app1 app2 app3 proxysql redis galera1 galera2 galera3 mongo1 mongo2 mongo3 nagios"
RUNNING="$(dc ps --services --status running 2>/dev/null | tr -d '\r')"
missing=0
for s in $EXPECTED; do
  echo "$RUNNING" | grep -qx "$s" || { fail "$s no esta corriendo"; missing=1; }
done
[ "$missing" = 0 ] && ok "los $(echo $EXPECTED | wc -w) servicios esperados estan corriendo"
bad_health="$(dc ps --format '{{.Service}} {{.Health}}' 2>/dev/null | grep -E 'unhealthy|starting' || true)"
[ -z "$bad_health" ] && ok "ningun contenedor unhealthy/starting" || fail "salud: $bad_health"

title "2. API de punta a punta"
code="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "$BASE_URL/api/health" || true)"
[ "$code" = 200 ] && ok "GET /api/health -> 200" || fail "GET /api/health -> $code"
echo "     traza: $(trace_of "$BASE_URL/api/health")"

title "3. Balanceo round-robin (15 peticiones)"
webs=""; apps=""
for i in $(seq 1 15); do
  tr="$(trace_of "$BASE_URL/api/health")"
  webs="$webs $(echo "$tr" | grep -o 'webnode[0-9]')"
  apps="$apps $(echo "$tr" | grep -o 'app[0-9]')"
done
nw="$(echo $webs | tr ' ' '\n' | sort -u | grep -c .)"; na="$(echo $apps | tr ' ' '\n' | sort -u | grep -c .)"
[ "$nw" = 3 ] && ok "las peticiones rotaron por los 3 nodos web" || fail "solo se vieron $nw nodos web"
[ "$na" = 3 ] && ok "las peticiones rotaron por los 3 nodos de API" || fail "solo se vieron $na nodos de API"

title "4. IPs virtuales (Keepalived)"
[ "$(vip_holder presentation)" = master ] && ok "172.30.0.250 la tiene presentation-lb-master" || fail "VIP de presentacion: $(vip_holder presentation)"
[ "$(vip_holder application)" = master ] && ok "172.31.0.250 la tiene application-lb-master" || fail "VIP de aplicacion: $(vip_holder application)"

title "5. MariaDB Galera"
size="$(galera_sql "SHOW STATUS LIKE 'wsrep_cluster_size';" galera1 | awk '{print $2}')"
cst="$(galera_sql "SHOW STATUS LIKE 'wsrep_cluster_status';" galera1 | awk '{print $2}')"
[ "$size" = 3 ] && ok "wsrep_cluster_size = 3" || fail "wsrep_cluster_size = ${size:-?}"
[ "$cst" = Primary ] && ok "wsrep_cluster_status = Primary" || fail "wsrep_cluster_status = ${cst:-?}"
for n in galera1 galera2 galera3; do
  st="$(galera_sql "SHOW STATUS LIKE 'wsrep_local_state_comment';" "$n" | awk '{print $2}')"
  [ "$st" = Synced ] && ok "$n: Synced" || fail "$n: ${st:-sin respuesta}"
done
marker="prueba-$(ts)"
galera_sql "CREATE DATABASE IF NOT EXISTS lab_check; CREATE TABLE IF NOT EXISTS lab_check.t (id INT PRIMARY KEY, v VARCHAR(40)); REPLACE INTO lab_check.t VALUES (1, '$marker');" galera1 >/dev/null
sleep 2
for n in galera2 galera3; do
  v="$(galera_sql "SELECT v FROM lab_check.t WHERE id = 1;" "$n")"
  [ "$v" = "$marker" ] && ok "escritura en galera1 leida en $n" || fail "$n no ve la escritura (leyo: '${v:-nada}')"
done
galera_sql "DROP DATABASE IF EXISTS lab_check;" galera1 >/dev/null

title "6. ProxySQL (enrutamiento lectura/escritura)"
curl -s -o /dev/null -m 10 "$BASE_URL/api/health"
online="$(proxysql_sql "SELECT COUNT(*) FROM runtime_mysql_servers WHERE status = 'ONLINE';" | tail -1)"
[ "$online" = 6 ] && ok "6 entradas ONLINE en runtime_mysql_servers (3 escritura + 3 lectura)" || fail "entradas ONLINE: ${online:-?} (esperado 6; revisa docker-compose.override.yml)"
echo "     consultas atendidas por servidor (hg 10 = escritura, 20 = lectura):"
proxysql_sql "SELECT hostgroup hg, srv_host, status, Queries FROM stats_mysql_connection_pool ORDER BY hostgroup, srv_host;" | sed 's/^/       /'

title "7. MongoDB replica set"
members="$(mongo_js 'rs.status().members.forEach(m => print(m.name + " " + m.stateStr))' mongo1 | grep 27017)"
echo "$members" | sed 's/^/     /'
[ "$(echo "$members" | grep -c PRIMARY)" = 1 ] && ok "hay 1 PRIMARY" || fail "PRIMARY: $(echo "$members" | grep -c PRIMARY)"
[ "$(echo "$members" | grep -c SECONDARY)" = 2 ] && ok "hay 2 SECONDARY" || fail "SECONDARY: $(echo "$members" | grep -c SECONDARY)"
rc="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "$BASE_URL/api/products/ST-001/reviews" || true)"
[ "$rc" = 200 ] && ok "GET /api/products/ST-001/reviews -> 200" || fail "resenas -> $rc"

title "8. Redis y cache"
[ "$(dc exec -T redis redis-cli ping </dev/null 2>/dev/null | tr -d '\r')" = PONG ] && ok "redis-cli ping -> PONG" || fail "redis no responde"
curl -s -o /dev/null -m 10 -X POST "$BASE_URL/api/cache/clear"
t1="$(trace_of "$BASE_URL/api/products/cheapest")"; t2="$(trace_of "$BASE_URL/api/products/cheapest")"
echo "$t1" | grep -q 'cache miss' && ok "1a consulta tras limpiar: cache miss (consulto la base de datos)" || fail "1a consulta sin 'cache miss': $t1"
echo "$t2" | grep -q 'cache hit'  && ok "2a consulta: cache hit (respondio Redis)" || fail "2a consulta sin 'cache hit': $t2"

title "9. Nagios"
ncode="$(curl -s -o /dev/null -m 10 -w '%{http_code}' -u "nagiosadmin:$(env_val NAGIOSADMIN_PASSWORD)" http://localhost:8088/ || true)"
[ "$ncode" = 200 ] && ok "Nagios responde en http://localhost:8088 (HTTP 200)" || fail "Nagios -> $ncode (revisa usuario nagiosadmin y NAGIOSADMIN_PASSWORD de .env)"

echo
echo "RESULTADO: $PASS correctas, $FAIL con falla"
echo "Evidencia guardada en: $OUT"
[ "$FAIL" = 0 ]
