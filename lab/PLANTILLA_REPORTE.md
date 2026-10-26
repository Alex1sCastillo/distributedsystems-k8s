# Pruebas de resiliencia, alta disponibilidad y carga

Tarea #995 · Sistema distribuido de tres capas · Equipo: Emiliano Burgos y Alexis Castillo

Llena cada tabla con los resultados reales de tus corridas. Donde diga "pegar", copia la salida del script.
Si algo no se probó, escribe por qué (no lo dejes en blanco).

## 0. Entorno de las pruebas

| Dato | Valor |
|---|---|
| Fecha | |
| Rama y commit (`git log --oneline -1`) | |
| Equipo (CPU / RAM) | |
| Sistema operativo | |
| Docker Desktop (`docker --version`) | |
| Memoria asignada a Docker | |
| Contenedores en ejecución (`docker compose ps`) | |

Todo corre en un solo equipo con Docker Desktop: las pruebas demuestran redundancia lógica entre contenedores,
no tolerancia a la caída del equipo completo.

## 1. Verificación base

Comando: `bash lab/checks.sh`

Resultado (pegar el bloque "RESULTADO" y las líneas con [FALLA], si hubo):

```
```

## 2. Pruebas de rendimiento

| Prueba | Herramienta y comando | Req/s | p50 | p95 | p99 | Errores | Observaciones |
|---|---|---|---|---|---|---|---|
| Smoke | `bash lab/load.sh ab -n 50 -c 2` | | | | | | |
| Carga | `bash lab/load.sh siege -c 50 -d 600` | | | | | | |
| Estrés | `bash lab/load.sh ramp` | | | | | | |
| Pico | `bash lab/load.sh spike` | | | | | | |
| Resistencia (soak) | `bash lab/load.sh jmeter -u 30 -r 30 -d 1200` | | | | | | |
| Efecto de caché | `bash lab/cache-effect.sh` | | | | | | |

Capacidad por capa (misma prueba, cambiando `-t`):

| Capa | Comando | Req/s | p95 | Errores |
|---|---|---|---|---|
| Un nodo web | `bash lab/load.sh ab -n 5000 -c 50 -t web` | | | |
| HAProxy de presentación | `bash lab/load.sh ab -n 5000 -c 50 -t lb-web` | | | |
| Un nodo de API | `bash lab/load.sh ab -n 5000 -c 50 -t app` | | | |
| HAProxy de aplicación | `bash lab/load.sh ab -n 5000 -c 50 -t app-lb` | | | |
| Base de datos vía ProxySQL | `bash lab/load.sh db -c 20 -q 5000` | | | |
| Todo el camino | `bash lab/load.sh ab -n 5000 -c 50` | | | |

Uso de CPU y memoria durante la prueba de carga (`bash lab/stats.sh`):

```
```

Objetivo propuesto: p95 < 200 ms y disponibilidad ≥ 99.9 %. ¿Se cumplió? ¿Dónde está el primer cuello de botella?

## 3. Pruebas de alta disponibilidad y failover

Cada una se corre con `bash lab/failover.sh <escenario>`. Caída = tiempo con respuestas fallidas seguidas.

| ID | Escenario | Esperado | Observado | Caída (s) | Peticiones fallidas | ¿Cumple? |
|---|---|---|---|---|---|---|
| F1 | `lb-pres-stop` | La IP virtual pasa al respaldo en ~3-4 s | | | | |
| F2 | `lb-pres-kill` | Igual | | | | |
| F3 | `lb-pres-pause` | Hipótesis: la IP virtual no se mueve (el puerto sigue aceptando conexiones) y las peticiones se cuelgan hasta reanudar | | | | |
| F4 | `lb-pres-checkfail` | El chequeo falla, baja la prioridad y el respaldo toma la IP | | | | |
| F5 | `lb-app-stop` | Igual que F1 en la IP 172.31.0.250 | | | | |
| F6 | `lb-app-kill` | Igual | | | | |
| F7 | `lb-app-pause` | Igual que F3 | | | | |
| F8 | `lb-app-checkfail` | Igual que F4 | | | | |
| F9 | `lb-pres-both` y `lb-app-both` | Caída total y recuperación al reiniciar | | | | |
| F10 | `web-1` | Cero o casi cero errores | | | | |
| F11 | `web-2` | Menos capacidad pero sigue sirviendo | | | | |
| F12 | `app-1` | Cero o casi cero errores | | | | |
| F13 | `app-2` | Menos capacidad pero sigue sirviendo | | | | |
| F14 | `galera3` | El clúster mantiene el quórum | | | | |
| F15 | `galera1` | Con ProxySQL el servicio debería seguir | | | | |
| F16 | `redis` | Degradación elegante, sin errores 500 | | | | |
| F17 | `mongo1` | Se elige otro primario y las reseñas siguen | | | | |
| F18 | `mongo-all` | Las reseñas dejan de funcionar; el catálogo idealmente sigue | | | | |
| F19 | `entry` | Caída total (limitación aceptada) | | | | |

Failback: después de reparar un balanceador, ¿la IP virtual vuelve al master sin oscilar? ¿Fue necesario reiniciar Keepalived a mano?

## 4. Chaos Engineering

Cada experimento: hipótesis, falla inyectada, comparación contra la hipótesis, recuperación y hallazgos.

### Experimento 1: fallas aleatorias de un contenedor a la vez

- Hipótesis de estado estable: disponibilidad ≥ 99 % y p95 < 0.5 s
- Comando: `bash lab/chaos-monkey.sh -m safe -r 8 -t 25 -w 25 -s ____`
- Rondas ejecutadas (pegar la bitácora de `lab/results/chaos-*.log`):

```
```

- Resultado (disponibilidad, p95, hipótesis cumplida o no):
- Hallazgos:

### Experimento 2: varias fallas simultáneas

- Comando: `bash lab/chaos-monkey.sh -m aggressive -r 6 -t 30 -w 30 -s ____`
- Resultado:
- Hallazgos:

### Experimento 3: falla compuesta (carga + falla + caché vaciada)

- Pasos: `bash lab/load.sh siege -c 30 -d 180` en una terminal; en otra, `bash lab/failover.sh app-1` y `curl -X POST http://localhost/api/cache/clear`
- Resultado:

### Experimento 4: reinicio completo

- Pasos: `bash stop.sh`, esperar, `bash start.sh`; medir cuánto tarda en estar sano y si Galera arranca sin intervención.
- Resultado:

No cubierto con estos scripts (fallas de red, de recursos y de reloj): indicar si se probó con otra herramienta
(por ejemplo Pumba) o dejarlo como trabajo futuro.

## 5. Observabilidad y alertas

Nagios: http://localhost:8088 (usuario `nagiosadmin`).

| Falla inyectada | ¿Nagios alertó? | Tiempo hasta la alerta | Captura |
|---|---|---|---|
| | | | |

Tiempo medio de detección (MTTD) y de recuperación (MTTR) observados:

¿Los registros (`docker compose logs`) bastan para reconstruir la línea de tiempo de una falla?

## 6. Hallazgos y limitaciones

Anota solo lo que comprobaste con una prueba. Puntos que la propia plantilla del curso espera revisar:

- Redis y su efecto cuando se detiene:
- Punto de entrada `presentation-entry`:
- Comportamiento del HAProxy en pausa frente a detenido:
- Reinicio de Keepalived tras reparar un HAProxy:
- Galera y ProxySQL (nodo principal de escritura):
- Otros:

## 7. Conclusiones
