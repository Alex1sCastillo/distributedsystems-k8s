# Laboratorio de pruebas

Scripts para probar el sistema levantado con `docker compose`: verificación base, carga, failover y caos.
Se ejecutan desde la raíz del repositorio con `bash lab/<script>.sh` (en Windows, desde Git Bash).

| Script | Para qué sirve | Ejemplo |
|---|---|---|
| `checks.sh` | Verificación base: contenedores, API, round-robin, IPs virtuales, Galera, ProxySQL, MongoDB, Redis, Nagios | `bash lab/checks.sh` |
| `probe.sh` | Hace una petición cada 0.5 s y mide disponibilidad, latencia y qué nodos respondieron | `bash lab/probe.sh -d 60` |
| `load.sh` | Carga con ab, Siege y JMeter dentro de contenedores; incluye prueba de estrés, pico y base de datos | `bash lab/load.sh ramp` |
| `failover.sh` | Inyecta una falla concreta con carga constante y mide la caída | `bash lab/failover.sh lb-pres-stop` |
| `chaos-monkey.sh` | Fallas aleatorias sobre contenedores con una hipótesis de estado estable | `bash lab/chaos-monkey.sh -m safe -r 6` |
| `stats.sh` | CPU y memoria por contenedor durante una prueba | `bash lab/stats.sh -d 120` |
| `cache-effect.sh` | Latencia con la caché de Redis vacía contra llena | `bash lab/cache-effect.sh` |

Todo lo que producen los scripts queda en `lab/results/` (carpeta ignorada por Git). Para subir una evidencia
concreta al repositorio: `git add -f lab/results/<archivo>`.

`PLANTILLA_REPORTE.md` es la plantilla para documentar los resultados.

## Detalles que conviene saber

- `load.sh` ejecuta las herramientas dentro de la red de Docker (no a través de `localhost`), así que mide el sistema
  y no el reenvío de puertos de Docker Desktop. La primera vez construye la imagen `lab-tools` con `bash lab/load.sh build`.
- `load.sh -t CAPA` permite medir cada capa por separado: `web`, `lb-web`, `app`, `app-lb` o `full` (todo el camino).
- Al reparar un HAProxy, los scripts también reinician su Keepalived: comparte la red del HAProxy y, si este se
  detuvo, se queda pegado a la red anterior.
- `chaos-monkey.sh` nunca toca `galera1`, `presentation-entry`, `nagios` ni `proxysql`, y no deja caer a la vez más de
  un nodo de Galera ni de MongoDB. La semilla (`-s`) permite repetir exactamente el mismo experimento.
