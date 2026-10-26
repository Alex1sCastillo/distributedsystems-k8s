#!/usr/bin/env bash
# lab/load.sh - pruebas de carga con ab, Siege y JMeter. Todo corre dentro de contenedores
# Docker conectados a la red del proyecto, asi no instalas nada en Windows.
#
# Uso:   ./lab/load.sh <herramienta> [opciones]
#   build                                              construye la imagen lab-tools (ab + siege); solo una vez
#   ab     -n PETICIONES -c CONCURRENTES [-t CAPA]     Apache Bench
#   ramp   [-t CAPA]                                   ab con 10, 25, 50, 100, 200 y 400 concurrentes (prueba de estres)
#   siege  -c USUARIOS -d SEGUNDOS [-t CAPA]           Siege (maximo 255 usuarios)
#   spike  [-t CAPA]                                   5 usuarios constantes + pico de 300 durante 20 s
#   jmeter -u USUARIOS -r RAMPA_S -d SEGUNDOS [-t CAPA]   JMeter con reporte HTML
#   db     -c CONCURRENTES -q CONSULTAS [-H proxysql|galera1]   mysqlslap contra la base de datos
# Capas (-t): full (por defecto, todo el camino) | web | lb-web | app | app-lb
#   full   presentation-entry -> HAProxy -> web -> HAProxy -> API -> datos
#   web    un nodo Nginx directo        lb-web  HAProxy de presentacion (IP virtual)
#   app    un nodo de la API directo    app-lb  HAProxy de aplicacion (IP virtual)
# Salida: pantalla y lab/results/<herramienta>-<fecha>.txt

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

TOOL="${1:-}"; shift || true
N=2000; C=50; D=60; U=50; R=10; Q=5000; LAYER=full; DBHOST=proxysql
while getopts "n:c:d:u:r:q:t:H:" opt; do
  case "$opt" in
    n) N="$OPTARG" ;; c) C="$OPTARG" ;; d) D="$OPTARG" ;; u) U="$OPTARG" ;; r) R="$OPTARG" ;;
    q) Q="$OPTARG" ;; t) LAYER="$OPTARG" ;; H) DBHOST="$OPTARG" ;; *) sed -n '2,17p' "$0"; exit 1 ;;
  esac
done

case "$LAYER" in
  full)   NET="$NET_EDGE"; URL="http://presentation-entry/api/products/cheapest" ;;
  web)    NET="$NET_EDGE"; URL="http://web1/" ;;
  lb-web) NET="$NET_EDGE"; URL="http://172.30.0.250/" ;;
  app)    NET="$NET_APP";  URL="http://app1:8080/products/cheapest" ;;
  app-lb) NET="$NET_APP";  URL="http://172.31.0.250:8080/products/cheapest" ;;
  *) echo "Capa desconocida: $LAYER"; exit 1 ;;
esac

env_val() { grep -E "^$1=" "$REPO_DIR/.env" 2>/dev/null | head -1 | cut -d= -f2- | tr -d '\r'; }
build_tools() { say "Construyendo la imagen $TOOLS_IMAGE (tarda 1-2 min la primera vez)..."; docker build -t "$TOOLS_IMAGE" "$LAB_DIR_HOST/tools"; }
need_tools() { docker image inspect "$TOOLS_IMAGE" >/dev/null 2>&1 || build_tools; }
run_tools() { docker run --rm --network "$NET" "$TOOLS_IMAGE" "$@"; }
LOGFILE="$RESULTS_DIR/${TOOL:-load}-$(ts).txt"

# ab: -l acepta respuestas de largo variable, -r no aborta por errores de socket
ab_once() { run_tools ab -l -r -s 30 -n "$2" -c "$1" "$URL"; }
ab_parse() {
  awk '
    /^Complete requests:/ { done = $3 }
    /^Failed requests:/   { failed = $3 }
    /^Non-2xx responses:/ { non2 = $3 }
    /^Requests per second:/ { rps = $4 }
    /^Time per request:.*\(mean\)$/ { mean = $4 }
    /^ +50%/ { p50 = $2 }
    /^ +95%/ { p95 = $2 }
    /^ +99%/ { p99 = $2 }
    END { printf "%s %s %s %s %s %s %s %s\n", done, failed, non2 + 0, rps, mean, p50, p95, p99 }'
}

case "$TOOL" in
  build) build_tools ;;

  ab)
    need_tools
    say "ab: $N peticiones, $C concurrentes -> $URL (capa: $LAYER)" | tee "$LOGFILE"
    ab_once "$C" "$N" 2>&1 | tee -a "$LOGFILE"
    ;;

  ramp)
    need_tools
    say "Prueba de estres con ab -> $URL (capa: $LAYER)" | tee "$LOGFILE"
    printf '%-6s %-10s %-9s %-7s %-10s %-10s %-6s %-6s %-6s\n' CONC HECHAS FALLIDAS NO-2XX REQ/S MEDIA_MS P50 P95 P99 | tee -a "$LOGFILE"
    for c in 10 25 50 100 200 400; do
      n=$((c * 20)); [ "$n" -lt 2000 ] && n=2000
      out="$(ab_once "$c" "$n" 2>&1)"
      echo "$out" >> "$LOGFILE.raw"
      # shellcheck disable=SC2046
      printf '%-6s %-10s %-9s %-7s %-10s %-10s %-6s %-6s %-6s\n' "$c" $(echo "$out" | ab_parse) | tee -a "$LOGFILE"
      sleep 5
    done
    say "Busca la fila donde FALLIDAS/NO-2XX dejan de ser 0 o P95 se dispara: ahi esta el primer cuello de botella." | tee -a "$LOGFILE"
    ;;

  siege)
    need_tools
    say "Siege: $C usuarios durante ${D}s -> $URL (capa: $LAYER)" | tee "$LOGFILE"
    run_tools siege -b -c "$C" -t "${D}S" "$URL" 2>&1 | tee -a "$LOGFILE"
    ;;

  spike)
    need_tools
    say "Pico de carga -> $URL (capa: $LAYER): 5 usuarios constantes durante 80 s, pico de 300 entre los segundos 20 y 40" | tee "$LOGFILE"
    bash "$LAB_DIR/probe.sh" -q -d 85 -n spike-probe > "$RESULTS_DIR/.spike-probe-$$.txt" 2>&1 &
    PROBE_PID=$!
    run_tools ab -l -r -s 30 -t 80 -n 1000000 -c 5 "$URL" > "$RESULTS_DIR/.spike-steady-$$.txt" 2>&1 &
    STEADY_PID=$!
    sleep 20
    say ">>> PICO: 300 usuarios durante 20 s" | tee -a "$LOGFILE"
    run_tools ab -l -r -s 30 -t 20 -n 1000000 -c 300 "$URL" 2>&1 | tee -a "$LOGFILE"
    say "Pico terminado; el sistema deberia recuperarse. Esperando a que cierre la prueba de fondo..." | tee -a "$LOGFILE"
    wait "$STEADY_PID"
    echo "--- carga constante (5 usuarios), mide si se vio afectada ---" | tee -a "$LOGFILE"
    grep -E 'Requests per second|Failed requests|Non-2xx|95%|99%' "$RESULTS_DIR/.spike-steady-$$.txt" | tee -a "$LOGFILE"
    kill -TERM "$PROBE_PID" 2>/dev/null; wait "$PROBE_PID" 2>/dev/null
    echo "--- sonda desde tu equipo durante todo el pico ---" | tee -a "$LOGFILE"
    cat "$RESULTS_DIR/.spike-probe-$$.txt" | tee -a "$LOGFILE"
    rm -f "$RESULTS_DIR/.spike-probe-$$.txt" "$RESULTS_DIR/.spike-steady-$$.txt"
    ;;

  jmeter)
    rest="${URL#http://}"; hostport="${rest%%/*}"; path="/${rest#*/}"
    host="${hostport%%:*}"; port="${hostport##*:}"; [ "$port" = "$hostport" ] && port=80
    name="jmeter-$(ts)"
    say "JMeter: $U usuarios, rampa ${R}s, duracion ${D}s -> $URL (capa: $LAYER)" | tee "$LOGFILE"
    docker run --rm --network "$NET" -v "$LAB_DIR_HOST:/lab" "$JMETER_IMAGE" \
      -n -t /lab/jmeter/store.jmx -Jhost="$host" -Jport="$port" -Jpath="$path" \
      -Jthreads="$U" -Jrampup="$R" -Jduration="$D" \
      -l "/lab/results/$name.jtl" -j "/lab/results/$name.log" -e -o "/lab/results/$name-report" 2>&1 | tee -a "$LOGFILE"
    say "Reporte HTML (abrelo en el navegador): lab/results/$name-report/index.html" | tee -a "$LOGFILE"
    ;;

  db)
    user="$(env_val CATALOG_DB_USER)"; pass="$(env_val CATALOG_DB_PASSWORD)"; dbname="$(env_val CATALOG_DB_NAME)"
    port=6033; [ "$DBHOST" = proxysql ] || port=3306
    say "mysqlslap: $C concurrentes, $Q consultas, 3 iteraciones -> $DBHOST:$port" | tee "$LOGFILE"
    # El cliente de MariaDB 11 exige TLS verificado y ProxySQL usa un certificado propio:
    # se prueban las variantes de la opcion hasta que una conecte.
    for sslopt in "--skip-ssl" "--ssl=0" "--skip-ssl-verify-server-cert" "--ssl-verify-server-cert=0"; do
      out="$(docker run --rm --network "$NET_DB" mariadb:11 mariadb-slap $sslopt -h "$DBHOST" -P "$port" -u "$user" -p"$pass" \
        --concurrency="$C" --number-of-queries="$Q" --iterations=3 --create-schema="$dbname" \
        --query="SELECT id, sku, name, price FROM products ORDER BY price ASC LIMIT 10" 2>&1)"
      if ! printf '%s' "$out" | grep -qE 'Error when connecting|unknown option|unknown variable|unrecognized|ERROR'; then break; fi
      say "mysqlslap fallo con $sslopt, pruebo otra variante..." | tee -a "$LOGFILE"
    done
    printf '%s\n' "$out" | tee -a "$LOGFILE"
    ;;

  *) sed -n '2,17p' "$0"; exit 1 ;;
esac
echo; say "Salida guardada en $LOGFILE"
