# Pruebas de resiliencia, alta disponibilidad y carga

Tarea #995, Sistemas Distribuidos. Equipo: Emiliano Burgos y Alexis Castillo.
Pruebas ejecutadas por Alexis Castillo el 24 y 25 de octubre de 2026 sobre la rama `mejoras-ha`.

Las capturas de pantalla de cada prueba están en el documento Word del reporte; aquí se indica con la leyenda «Captura» a qué prueba corresponden.


## Resumen

Se probó el sistema de tres capas de la Tarea #995 (HAProxy y Keepalived en presentación y aplicación, tres nodos web, tres nodos de API, MariaDB Galera de tres nodos detrás de ProxySQL, MongoDB con réplicas, Redis y Nagios) ejecutando los puntos 1 a 5 del plan de pruebas: verificación base, rendimiento, alta disponibilidad y failover, ingeniería del caos y observabilidad. Todo corrió en un solo equipo con Docker Desktop, así que las pruebas demuestran redundancia lógica entre contenedores y no tolerancia a la caída del equipo completo.

Los resultados principales son estos:

| Tema | Resultado |
|---|---|
| Verificación base | 22 de 22 comprobaciones correctas con el sistema recién levantado. |
| Caída de un componente | Con un web, un nodo de API, un HAProxy detenido, un nodo de Galera o un nodo de MongoDB caído, el servicio siguió. Se perdieron entre 0 y 3 peticiones (caída de ~1 s a ~4 s) mientras se detectaba la falla. |
| ProxySQL | Las escrituras van solo a galera1 y las lecturas se reparten en los tres nodos. Al caer galera1 el servicio siguió con ~4 s de caída. Antes era un punto único de falla. |
| Reinicio completo | Apagado ordenado en 55 s y arranque con `start.sh` en 31 s, sin pasos manuales; sano en la primera verificación (18 s después). |
| Chaos Monkey, modo seguro | Disponibilidad 99.06 % y p95 de 0.0065 s con ocho rondas de falla de un contenedor. Hipótesis cumplida (la sonda midió las rondas 1 a 4). |
| Chaos Monkey, modo agresivo | Disponibilidad 76.46 %, caída más larga de ~48 s. Hipótesis no cumplida, causada sobre todo por la pausa de Redis. |
| Problema grave 1: Redis | Con Redis detenido o en pausa la API no se degrada: las peticiones se quedan sin respuesta (~32 s en la prueba F16). |
| Problema grave 2: HAProxy en pausa | Un HAProxy pausado no pierde la IP virtual, porque el chequeo de Keepalived solo comprueba que el puerto acepte conexiones. Caída de 27 a 30 s hasta reanudar. |
| Cuello de botella | La capa de presentación (Nginx y HAProxy) limita el sistema a ~2,700 req/s. Con carga sostenida por encima de ~1,400 req/s los nodos web devuelven 502 por agotamiento de puertos hacia la API (10 % de errores en la prueba de 20 minutos). |
| Nagios | Detectó la caída de web2 en 8 min 54 s y la recuperación en 7 min 36 s, porque revisa cada 10 minutos. No vigila ProxySQL, Keepalived, las IP virtuales ni el punto de entrada. |


## 0. Entorno de las pruebas

| Dato | Valor |
|---|---|
| Fecha | 24 y 25 de octubre de 2026 |
| Rama y commit | Rama `mejoras-ha`, commit `994a76a`; todas las pruebas se hicieron sobre ese commit. Emiliano publicó después el commit `37d8ebc`, que según el diff solo elimina `INFORME_IMPLEMENTACION.md` y no cambia el sistema. |
| Equipo (CPU / RAM) | AMD Ryzen 5 5600X, 32 GB de RAM |
| Sistema operativo | Windows 11, terminal MSYS2 UCRT64 (Git Bash) |
| Docker | Docker 29.9.2 y Docker Compose 5.6.1, con Docker Desktop sobre WSL2 |
| Memoria asignada a Docker | 16 GB, 6 procesadores y 4 GB de swap (`.wslconfig`) |
| Contenedores en ejecución | 24 servicios más 3 contenedores de inicialización (`catalog-init`, `mongo-keyfile-init`, `mongo-init`), 27 en total |
| Archivos agregados para las pruebas | `lab/` (scripts), `docker-compose.override.yml` (configuración de ProxySQL) y `.gitattributes`. No se modificó ningún archivo existente del repositorio. |

Las herramientas de carga (ApacheBench, Siege y JMeter) corren dentro de contenedores conectados a la red de Docker, por lo que miden el sistema y no el reenvío de puertos de Docker Desktop. La disponibilidad y las caídas de las pruebas de failover y de caos se miden con una sonda propia (`lab/probe.sh`) que hace aproximadamente una petición por segundo (intervalo configurado de 0.5 s más el tiempo de cada petición) desde el equipo anfitrión.


## 1. Verificación base

Comando: `bash lab/checks.sh`. El script revisa nueve cosas: que corran los 24 servicios, la API de punta a punta, el balanceo round-robin, las IP virtuales de Keepalived, el clúster Galera (tamaño, estado y replicación de una escritura), el enrutamiento lectura/escritura de ProxySQL, el replica set de MongoDB, Redis (caché fallida y acertada) y Nagios.

Resultado: **22 correctas, 0 con falla**. La figura 1 muestra la tienda y la consola de Nagios abiertas; la figura 2 muestra el final de la salida del script.

*Captura (figura 1 del documento Word): Interfaz web de la tienda (izquierda) y consola de Nagios (derecha). La tienda muestra, para cada petición, los componentes por los que pasó.*

*Captura (figura 2 del documento Word): Final de la salida de checks.sh: ProxySQL con 6 entradas ONLINE, MongoDB con 1 primario y 2 secundarios, Redis con caché fallida y luego acertada, Nagios respondiendo, y el resultado 22 correctas y 0 con falla.*

La trazabilidad de cada petición viaja en la cabecera `X-Request-Trace`. En la figura 3 una consulta con la caché vacía pasa por presentation-lb-master, webnode1, application-lb-master, app3, redis (caché fallida), proxysql y redis (escritura de caché). En la figura 4, la misma consulta repetida responde desde Redis (caché acertada) sin llegar a ProxySQL.

*Captura (figura 3 del documento Word): Herramientas de desarrollo del navegador: la cabecera X-Request-Trace muestra el camino completo con la caché vacía (cache miss).*

*Captura (figura 4 del documento Word): La misma consulta con la caché llena: el camino termina en Redis (cache hit) y no llega a la base de datos.*


## 2. Pruebas de rendimiento

Todas las pruebas se hicieron contra `/api/products/cheapest` salvo donde se indica. Cada prueba se corrió una sola vez, así que las cifras son una muestra y no un promedio de varias corridas.

| Prueba | Herramienta y comando | Req/s | p50 | p95 | p99 | Errores | Observaciones |
|---|---|---|---|---|---|---|---|
| Smoke | `bash lab/load.sh ab -n 50 -c 2` | 968.58 | 2 ms | 3 ms | 5 ms | 0 | 50 peticiones, 2 concurrentes |
| Carga | `bash lab/load.sh siege -c 50 -d 600` | 1,288.17 | n/d | n/d | n/d | 0 de 771,858 | Disponibilidad 100 %, respuesta media 0.04 s, transacción más larga 0.52 s |
| Estrés | `bash lab/load.sh ramp` | 2,249 a 2,961 | 4 a 126 ms | 7 a 234 ms | 11 a 300 ms | 0 | Subió de 10 a 400 usuarios; ver la tabla siguiente |
| Pico | `bash lab/load.sh spike` | 1,042.63 durante el pico | 167 ms | 810 ms | 1,130 ms | 0 de 20,855 | 300 usuarios durante 20 s sobre 5 constantes; sonda desde el equipo: 73 de 73 correctas |
| Resistencia (soak) | `bash lab/load.sh jmeter -u 30 -r 30 -d 1200` | 1,538.48 | 15 ms | 65 ms | 99 ms | 185,204 de 1,846,101 (10.03 %) | Todos los errores fueron 502 Bad Gateway; ver sección 6 |
| Efecto de caché | `bash lab/cache-effect.sh` | n/a | 4.9 a 3.8 ms | 6.0 a 4.7 ms | 6.1 a 5.1 ms | 0 | Sin caché 5.0 ms de media, con caché 4.0 ms (1.3 veces más rápido) |

La prueba de pico se repitió después de corregir la sonda (la primera corrida no es válida, ver el apéndice). Durante el pico de 300 usuarios la carga constante de 5 usuarios siguió sin fallos (830.79 req/s, p95 de 12 ms y p99 de 21 ms), y al terminar `checks.sh` volvió a dar 22 correctas.

*Captura (figura 5 del documento Word): Prueba smoke con ApacheBench: 50 peticiones, 968.58 req/s y ningún fallo.*

*Captura (figura 6 del documento Word): Prueba de carga con Siege (600 s, 50 usuarios): 771,858 transacciones, disponibilidad 100 %, 1,288.17 transacciones por segundo. En la ventana pequeña, el uso de CPU y memoria medido con stats.sh en paralelo.*


### Estrés: de 10 a 400 usuarios concurrentes

| Usuarios | Peticiones | Fallidas | Req/s | Media (ms) | p50 | p95 | p99 |
|---|---|---|---|---|---|---|---|
| 10 | 2,000 | 0 | 2,249.10 | 4.446 | 4 | 7 | 11 |
| 25 | 2,000 | 0 | 2,313.13 | 10.808 | 10 | 19 | 24 |
| 50 | 2,000 | 0 | 2,913.04 | 17.164 | 16 | 27 | 34 |
| 100 | 2,000 | 0 | 2,819.68 | 35.465 | 33 | 58 | 71 |
| 200 | 4,000 | 0 | 2,960.99 | 67.545 | 62 | 108 | 155 |
| 400 | 8,000 | 0 | 2,899.23 | 137.968 | 126 | 234 | 300 |

Hasta 400 usuarios no hubo ningún fallo. El rendimiento deja de crecer a partir de 50 usuarios (~2,900 req/s) y desde ahí lo único que aumenta es la latencia: con 400 usuarios el p95 llega a 234 ms y supera el objetivo de 200 ms (con 200 usuarios fue de 108 ms). No se llegó a un punto de ruptura con esta prueba.

*Captura (figura 7 del documento Word): Prueba de estrés con ApacheBench: tabla por nivel de concurrencia, sin fallos hasta 400 usuarios.*


### Resistencia con JMeter

JMeter ejecutó 30 usuarios durante 20 minutos (1,846,101 peticiones) a 1,538 req/s, con media de 19.14 ms, mediana de 15 ms, p95 de 65 ms, p99 de 99 ms y máximo de 503 ms. Hubo 185,204 errores (10.03 %) y todos fueron `502 Bad Gateway`. La causa se investiga en la sección 6; en resumen, es un agotamiento de puertos en los nodos web.

*Captura (figura 8 del documento Word): Tablero de JMeter: estadísticas totales y tabla de errores (100 % son 502 Bad Gateway).*

*Captura (figura 9 del documento Word): Salida de JMeter en la terminal: el porcentaje de errores se mantuvo cerca de 10 % durante todo el tiempo, no concentrado en un momento.*


### Efecto de la caché

Con Redis vacío (consulta a MariaDB en cada petición) la latencia media fue de 5.0 ms y el p95 de 6.0 ms; con Redis lleno, 4.0 ms y 4.7 ms. La mejora es de 1.3 veces. Es pequeña porque la consulta de este catálogo ya es muy barata para la base de datos, así que la caché ahorra poco tiempo por petición. Su valor real aparecería con consultas más pesadas.

*Captura (figura 10 del documento Word): Comparación de latencia con la caché de Redis vacía y llena (100 muestras en cada caso).*


### Base de datos a través de ProxySQL

Con `mysqlslap`: 20 clientes concurrentes, 5,000 consultas y 3 iteraciones contra ProxySQL (puerto 6033). El tiempo promedio por iteración fue de 0.277 s (mínimo 0.241 s, máximo 0.330 s), es decir, unas **18,000 consultas por segundo**. La base de datos no es el cuello de botella. La primera ejecución falló por un error de certificado del cliente, que se corrigió (ver el apéndice).


### Capacidad por capa

La misma prueba (ApacheBench, 5,000 peticiones, 50 concurrentes) apuntada a cada capa por separado:

| Capa | Comando | Req/s | p95 | Errores |
|---|---|---|---|---|
| Un nodo web | `bash lab/load.sh ab -n 5000 -c 50 -t web` | 1,823 | 32 ms | 0 |
| HAProxy de presentación | `bash lab/load.sh ab -n 5000 -c 50 -t lb-web` | 2,768 | 30 ms | 0 |
| Un nodo de API | `bash lab/load.sh ab -n 5000 -c 50 -t app` | 3,602 | 15 ms | 0 |
| HAProxy de aplicación | `bash lab/load.sh ab -n 5000 -c 50 -t app-lb` | 6,361 | 13 ms | 0 |
| Base de datos vía ProxySQL | `bash lab/load.sh db -c 20 -q 5000` | ~18,000 consultas/s | n/a | 0 |
| Todo el camino | `bash lab/load.sh ab -n 5000 -c 50` | 2,665 | 33 ms | 0 |

La API (incluido su HAProxy) soporta más del doble que la capa de presentación, y el camino completo rinde casi igual que el HAProxy de presentación solo (2,665 contra 2,768 req/s). Por eso el primer cuello de botella está en la **capa de presentación** (Nginx y HAProxy), no en la API ni en la base de datos. Una salvedad: la prueba del nodo web pide la página principal (`/`) y no la API, así que no es una comparación exacta.

*Captura (figura 11 del documento Word): Salida de las cinco pruebas de capacidad por capa.*

*Captura (figura 12 del documento Word): Tabla de capacidad por capa.*


### Uso de CPU y memoria durante la carga

Medido con `bash lab/stats.sh -d 120` mientras corría la prueba de carga de Siege (figura 6). Se muestran los contenedores más cargados; la CPU se expresa en porcentaje de un núcleo, por lo que puede pasar de 100 %.

| Contenedor | CPU máx. (%) | CPU media (%) | Memoria máx. (MiB) |
|---|---|---|---|
| web1, web2 y web3 | 115.7 a 116.6 | 74.6 a 76.4 | 13.8 a 14.0 |
| Contenedor de Siege (generador de carga) | 82.3 | 48.7 | 49.6 |
| application-lb-master | 64.3 | 41.6 | 79.9 |
| presentation-entry | 63.0 | 40.7 | 79.7 |
| presentation-lb-master | 60.5 | 38.1 | 80.2 |
| mongo1, mongo2 y mongo3 | 54.5 a 58.3 | 6.2 a 12.8 | 409.7 a 413.6 |
| app2 y app3 | 29.4 a 29.9 | 19.5 a 20.3 | 75.4 a 78.6 |

Los tres nodos web son los más cargados (CPU media cercana a 75 %), mientras que los nodos de API trabajan al 20 %. Esto coincide con la conclusión de que el límite está en la presentación. MongoDB es lo que más memoria ocupa (unos 410 MiB por nodo).

**Objetivo propuesto: p95 menor a 200 ms y disponibilidad de 99.9 % o más.** Se cumplió en las pruebas cortas y de carga (Siege con 100 % de disponibilidad; p95 de 33 ms en todo el camino; p95 de 108 ms con 200 usuarios). No se cumplió con 400 usuarios (p95 de 234 ms), durante el pico de 300 usuarios (p95 de 810 ms) ni en la prueba de resistencia de 20 minutos (10 % de errores 502). **El primer cuello de botella** es la capa de presentación, y el segundo límite, bajo carga sostenida, es el agotamiento de puertos entre los nodos web y la API (sección 6).


## 3. Pruebas de alta disponibilidad y failover

Cada escenario se corre con `bash lab/failover.sh <escenario>`: mide 20 s de línea base, inyecta la falla, la mantiene unos 40 s, la repara y mide otros 30 s. La caída es el tiempo con respuestas fallidas seguidas. La sonda hace aproximadamente una petición por segundo, por lo que cada escenario es una muestra de 55 a 95 peticiones, y la caída tiene una precisión de ±1 s. Por eso los porcentajes de disponibilidad de estas pruebas no son representativos y aquí se reportan las peticiones fallidas y los segundos de caída.

Las pruebas se hicieron en dos tandas. En la primera (los 19 escenarios) la sonda tenía un error y reportó 0 % de disponibilidad en todos los casos, así que **las cifras de esa corrida no son válidas** (ver el apéndice); de ella solo se conserva lo cualitativo, como a qué balanceador pasó la IP virtual. Los escenarios con medición válida se repitieron con la sonda corregida en tres lotes (F1, F4, F10, F12 y F16; luego F14 y F15; luego F3, F7, F9 y F17). Los que no se repitieron por tiempo aparecen como «sin medir».

| ID | Escenario | Esperado | Observado | Caída (s) | Fallidas | ¿Cumple? |
|---|---|---|---|---|---|---|
| F1 | `lb-pres-stop` | La IP virtual pasa al respaldo en ~3-4 s | La IP virtual pasó al HAProxy de respaldo y volvió al master al repararlo | ~1 | 1 de 85 | Sí |
| F2 | `lb-pres-kill` | Igual | Sin medición válida; el registro muestra que la IP pasó al respaldo y volvió al master | n/d | n/d | Sin medir |
| F3 | `lb-pres-pause` | Hipótesis: la IP virtual no se mueve y las peticiones se cuelgan hasta reanudar | La IP no pasó al respaldo; las peticiones se quedaron sin respuesta hasta reanudar el contenedor | ~27 | 10 de 55 | Hipótesis confirmada |
| F4 | `lb-pres-checkfail` | El chequeo falla, baja la prioridad y el respaldo toma la IP | La IP pasó al respaldo sin perder peticiones y volvió al master al reparar | 0 | 0 de 83 | Sí |
| F5 | `lb-app-stop` | Igual que F1 en la IP 172.31.0.250 | Sin medición válida; el registro muestra IP al respaldo y de vuelta al master | n/d | n/d | Sin medir |
| F6 | `lb-app-kill` | Igual | Sin medición válida; el registro muestra IP al respaldo y de vuelta al master | n/d | n/d | Sin medir |
| F7 | `lb-app-pause` | Igual que F3 | La IP no pasó al respaldo; las peticiones se quedaron sin respuesta hasta reanudar | ~30 | 11 de 56 | Hipótesis confirmada |
| F8 | `lb-app-checkfail` | Igual que F4 | Sin medición válida; el registro muestra IP al respaldo y de vuelta al master | n/d | n/d | Sin medir |
| F9 | `lb-pres-both` y `lb-app-both` | Caída total y recuperación al reiniciar | Caída total mientras los dos balanceadores estuvieron detenidos; recuperación automática con la IP de vuelta en el master | ~39 y ~37 | 14 de 59 y 13 de 61 | Sí (caída esperada) |
| F10 | `web-1` | Cero o casi cero errores | Se perdieron 3 peticiones mientras HAProxy detectaba la caída; después normal | ~1 | 3 de 76 | Sí |
| F11 | `web-2` | Menos capacidad pero sigue sirviendo | Sin medición válida (este escenario detiene web1 y web2 a la vez) | n/d | n/d | Sin medir |
| F12 | `app-1` | Cero o casi cero errores | 2 peticiones perdidas; en el Experimento 3, con carga encima, también 2 de 90 | ~1 | 2 de 78 | Sí |
| F13 | `app-2` | Menos capacidad pero sigue sirviendo | Sin medición válida (este escenario detiene app1 y app2 a la vez) | n/d | n/d | Sin medir |
| F14 | `galera3` | El clúster mantiene el quórum | El clúster siguió con 2 de 3 nodos y volvió a 3 al reparar | ~1 | 2 de 85 | Sí |
| F15 | `galera1` | Con ProxySQL el servicio debería seguir | El servicio siguió: ProxySQL redirigió las escrituras a galera2 y galera3 | ~4 | 3 de 77 | Sí, con reservas (sección 6) |
| F16 | `redis` | Degradación elegante, sin errores 500 | La API dejó de responder mientras Redis estuvo detenido; las peticiones llegaron al tiempo límite de 2 s de la sonda | ~32 | 27 de 71 | No |
| F17 | `mongo1` | Se elige otro primario y las reseñas siguen | La sonda no registró ningún fallo | 0 | 0 de 94 | Sí |
| F18 | `mongo-all` | Las reseñas dejan de funcionar; el catálogo idealmente sigue | Sin medición válida | n/d | n/d | Sin medir |
| F19 | `entry` | Caída total (limitación aceptada) | Sin medición válida; caída total esperada por diseño (un solo punto de entrada) | n/d | n/d | Sin medir |

**Failback.** Después de reparar un balanceador, la IP virtual volvió al master en todos los escenarios, sin oscilar entre los dos nodos. Pero hubo que recrear el contenedor de Keepalived a mano en la primera tanda: Keepalived comparte la red del contenedor de HAProxy, y si el HAProxy se detuvo, Keepalived se queda pegado a la red anterior y en el contenedor de respaldo de aplicación entró en un bucle con el mensaje «daemon is already running». Un simple reinicio no lo arregla; se resuelve recreándolo (`docker compose up -d --force-recreate --no-deps`). Los scripts de prueba ya lo hacen solos al reparar un HAProxy.


## 4. Chaos Engineering

Los experimentos 1 y 2 usan `lab/chaos-monkey.sh`: en cada ronda elige al azar uno o varios contenedores (nunca `galera1`, `presentation-entry`, `nagios` ni `proxysql`, y nunca más de un nodo de Galera o de MongoDB a la vez), les aplica `stop`, `kill` o `pause` y los repara. Una semilla (`-s`) permite repetir exactamente el mismo experimento. La sonda mide la disponibilidad y la latencia durante todo el experimento.


### Experimento 1: fallas aleatorias de un contenedor a la vez

- **Hipótesis de estado estable:** disponibilidad de 99 % o más y p95 menor a 0.5 s.
- **Comando:** `bash lab/chaos-monkey.sh -m safe -r 8 -t 25 -w 25 -s 1026`

| Ronda | Falla | Hora |
|---|---|---|
| 1 | pause: web1 | 22:09:22 a 22:09:47 |
| 2 | stop: application-lb-master | 22:10:13 a 22:10:42 |
| 3 | kill: galera3 | 22:11:08 a 22:11:34 |
| 4 | stop: mongo3 | 22:15:32 a 22:15:59 |
| 5 | stop: galera2 | 22:19:42 a 22:20:09 |
| 6 | stop: application-lb-master | 22:23:50 a 22:24:18 |
| 7 | stop: mongo3 | 22:24:59 a 22:25:25 |
| 8 | pause: mongo2 | 22:29:11 a 22:29:37 |

**Resultado:** 641 peticiones, 635 correctas y 6 fallidas. Disponibilidad **99.06 %**, p95 de 0.0065 s y p99 de 0.010 s (máximo 0.760 s). Hubo seis caídas de una petición cada una; la más temprana fue a las 22:09:24, al inicio de la ronda 1 (pausa de web1). **Hipótesis cumplida.** En el resumen aparecen 33 respuestas del HAProxy de aplicación de respaldo, es decir, cuando se detuvo application-lb-master el tráfico pasó al respaldo.

**Salvedades.** (1) La sonda tenía un tiempo fijo de unos 590 s calculado para rondas de 70 s, y el experimento duró 24 minutos, así que la medición cubre las rondas 1 a 4 (hasta ~22:19); las rondas 5 a 8 no entraron en la cifra. (2) El experimento se alargó porque, tras las rondas de Galera y MongoDB, el script esperó 150 s a que el clúster volviera a tener 3 nodos y mostró el aviso «no volvieron a 3 nodos». Era un falso negativo de la comprobación (MongoDB sí estaba sano, como confirmó `checks.sh`), que se corrigió después. (3) Al terminar, `checks.sh` dio 21 correctas y 1 falla: ProxySQL dejó a galera2 y galera3 en `SHUNNED` en el grupo de escritura (ver sección 6).

*Captura (figura 13 del documento Word): Bitácora y resumen del Experimento 1: ocho rondas, 99.06 % de disponibilidad, hipótesis cumplida.*


### Experimento 2: varias fallas simultáneas

- **Comando:** `bash lab/chaos-monkey.sh -m aggressive -r 6 -t 30 -w 30 -s 2026`

| Ronda | Fallas simultáneas |
|---|---|
| 1 | pause: presentation-lb-master; kill: galera2 |
| 2 | pause: application-lb-backup; pause: app2; pause: mongo3 |
| 3 | pause: presentation-lb-backup; kill: application-lb-backup; pause: app2 |
| 4 | pause: redis; stop: mongo3 |
| 5 | pause: redis; kill: web2 |
| 6 | pause: mongo3; pause: app3; pause: app1 |

**Resultado:** 378 peticiones, 289 correctas y 89 fallidas. Disponibilidad **76.46 %**, 12 caídas detectadas, p95 de 0.008 s. La caída más larga fue de ~48 s (41 peticiones fallidas seguidas) a partir de las 22:50:23, que coincide con la ronda 4, en la que se pausó Redis. **Hipótesis no cumplida.**

**Hallazgos.** (1) La pausa de Redis tumba la API durante todo el tiempo que dura (igual que en F16). Es la causa más clara de la caída más larga y probablemente de otra parte de las fallidas en la ronda 5, que también pausó Redis. (2) La pausa de presentation-lb-master en la ronda 1 también debió producir una caída, porque con el HAProxy pausado la IP virtual no pasa al respaldo (F3), pero no se desglosaron una por una las 12 caídas, por lo que no se puede asignar cada una a su ronda. (3) Al terminar, `checks.sh` dio 21 correctas y 1 falla: ProxySQL con galera2 en `SHUNNED`, que requirió refrescar su configuración.

*Captura (figura 14 del documento Word): Resumen del Experimento 2: 76.46 % de disponibilidad y una caída de 48 s, hipótesis no cumplida.*


### Experimento 3: falla compuesta (carga, falla y caché vaciada)

Se lanzó `bash lab/load.sh siege -c 30 -d 180` y, en otra terminal, `bash lab/failover.sh app-1 -b 20 -f 40 -a 30` junto con `curl -X POST http://localhost/api/cache/clear` a los 25 s, es decir, durante la caída de app-1.

**Resultado.** Siege completó 215,060 transacciones exitosas y 31 fallidas (disponibilidad 99.99 %), a 1,198.77 transacciones por segundo y con una respuesta media de 0.02 s. La sonda registró 2 peticiones fallidas de 90 (una caída de ~1 s desde las 17:37:33) con p95 de 0.048 s. app-1 volvió a recibir tráfico al repararla, sin intervención. Al terminar, `checks.sh` dio 22 correctas y 0 fallas.

**Hallazgos.** (1) La pérdida fue de 31 peticiones de más de 215,000 (0.014 %), es decir, «casi cero errores». (2) La transacción más lenta duró 20.04 s, probablemente una petición en vuelo hacia el nodo que se detuvo; casi todas las demás no lo notaron. (3) La pérdida de la sonda coincide en el tiempo con la caída de app-1 y con el vaciado de la caché, así que no se puede separar el efecto de cada uno. **La hipótesis se cumplió.**

*Captura (figura 15 del documento Word): Experimento 3, terminal 1: resultado de Siege.*

*Captura (figura 16 del documento Word): Experimento 3, terminal 2: failover de app-1 con el vaciado de la caché a los 25 s.*


### Experimento 4: reinicio completo

Con el sistema sano se apagaron los contenedores en orden (primero `galera2` y `galera3`, luego el resto y `galera1` al final) con `docker compose stop -t 60`, y se arrancó con el `start.sh` del repositorio.

| Medida | Valor |
|---|---|
| Apagado ordenado | 55 s (18:24:19 a 18:25:14); `docker ps` quedó vacío |
| Arranque con start.sh | 31.2 s (línea real de `time`), sin intervención manual |
| Comprobación previa de Galera | `start.sh` verificó `safe_to_bootstrap: 1` en galera1 antes de levantar nada |
| Arranque de contenedores | 27 de 27; el clúster Galera quedó con 3 nodos |
| Sano según checks.sh | En la primera verificación, 18 s después de terminar start.sh, sin fallas |
| Total aproximado | Unos 50 s desde el inicio del arranque hasta el sistema completamente sano |

**Hallazgos.** (1) Un reinicio completo se recupera solo, sin pasos manuales, siempre que el apagado sea ordenado. (2) Galera solo puede rearmarse con el nodo principal en `safe_to_bootstrap: 1`, es decir, galera1 debe ser el último en apagarse; en pruebas anteriores, cuando galera1 cayó mientras los demás nodos seguían vivos, quedó con `safe_to_bootstrap=0` y no pudo volver a arrancar como principal (sección 6). (3) El `start.sh` comprueba ese estado antes de levantar el proyecto, lo que evita arrancar un clúster inconsistente. (4) Justo después del arranque la caché de Redis está vacía, así que las primeras respuestas son más lentas.

**No cubierto con estos scripts:** fallas de red (latencia, pérdida de paquetes, particiones), de recursos (CPU o memoria saturada) y de reloj. Quedan como trabajo futuro con otra herramienta, por ejemplo Pumba.


## 5. Observabilidad y alertas

Nagios Core 4.5.12 (http://localhost:8088, usuario `nagiosadmin`) vigila 17 hosts y 17 servicios: los dos HAProxy de presentación, los dos de aplicación, los tres nodos web, los tres de API, los tres de Galera, los tres de MongoDB y Redis. En estado sano mostró 17 hosts arriba y 17 servicios en OK (figuras 17 a 21).

*Captura (figura 17 del documento Word): Vista táctica de Nagios con 17 hosts UP y 17 servicios OK.*

*Captura (figura 18 del documento Word): Estado de los 17 hosts monitoreados.*

*Captura (figura 19 del documento Word): Mapa de red de Nagios.*

*Captura (figura 20 del documento Word): Estado de los 17 servicios, todos en OK antes de provocar la falla.*

*Captura (figura 21 del documento Word): Detalle de un servicio (presentation-lb-master): estado OK, intento 1/3 en estado definitivo (HARD).*

Para medir la detección se detuvo el contenedor de web2 y se reparó después, sin forzar revisiones, para observar el comportamiento natural de Nagios.

| Falla inyectada | ¿Nagios alertó? | Tiempo hasta la alerta | Captura |
|---|---|---|---|
| `docker compose stop web2` a las 18:34:27 | Sí. Servicio Website HTTP de web2 en UNKNOWN: «check_http: Invalid hostname/address - web2» | 8 min 54 s (alerta a las 18:43:21) | Figuras 22 y 23 |

| Medida | Valor | Cómo se obtuvo |
|---|---|---|
| MTTD (detección) | 8 min 54 s | Falla a las 18:34:27; cambio de estado del servicio a las 18:43:21 (23:43:21 en la hora UTC de Nagios) |
| MTTR del host | 2 min 6 s | Reparado a las 18:55:45; host web2 de nuevo UP a las 18:57:51 (los hosts se revisan cada 5 min) |
| MTTR del servicio | 7 min 36 s | Reparado a las 18:55:45; servicio de nuevo OK a las 19:03:21 (los servicios se revisan cada 10 min) |

*Captura (figura 22 del documento Word): Tabla de servicios con web2 en UNKNOWN y el resto en OK.*

*Captura (figura 23 del documento Word): Detalle del servicio web2: UNKNOWN, mensaje «Invalid hostname/address - web2», cambio de estado a las 23:43:21 (UTC).*

**Hallazgos de Nagios.**

- **Detección lenta.** Los servicios se revisan cada 10 minutos (`check_interval 10`), con 3 intentos y reintentos cada 1 o 2 minutos, por lo que en el peor caso una falla tarda entre 12 y 14 minutos en confirmarse (en esta prueba, el servicio quedó en estado definitivo desde la primera revisión que lo detectó). Para un sistema de alta disponibilidad es demasiado; se resolvería reduciendo `check_interval` y `retry_interval` en los servicios críticos.
- **UNKNOWN en vez de CRITICAL.** Al detenerse un contenedor su nombre desaparece de la red de Docker, el plugin no puede resolverlo y responde UNKNOWN. Una alerta que dependa de CRITICAL no se dispararía.
- **Alcance incompleto.** Nagios no vigila ProxySQL, Keepalived, las IP virtuales ni presentation-entry. La caída de cualquiera de ellos pasaría desapercibida; en el Experimento 2 el deterioro de ProxySQL (galera2 y galera3 en SHUNNED) solo se vio con `checks.sh`.
- **Registros que rotan.** El Event Log de Nagios se rota cada día a las 00:00 UTC, por lo que una falla del día anterior se busca en el archivo anterior.

**¿Los registros bastan para reconstruir la línea de tiempo de una falla?** En gran parte sí: `docker compose logs` permitió localizar el origen de los 502 (el error `connect() to 172.31.0.250:8080 failed (99: Address not available)` en los Nginx de los nodos web) y los registros de Galera y de Keepalived explicaron los problemas de arranque. Las dificultades son que cada componente usa su propia zona horaria y formato (Nagios en UTC, los scripts en hora local), y que sin la sonda no se sabe cuánto tiempo vio el usuario la falla.


## 6. Hallazgos y limitaciones

Solo se anota lo que se comprobó con una prueba.


### Redis y su efecto cuando se detiene

Con Redis detenido (F16) la API no se degrada: las peticiones no reciben respuesta, ni siquiera un error, y llegan al tiempo límite de 2 s de la sonda (código 000). Fueron 27 peticiones seguidas, ~32 s. Lo mismo ocurrió en el Experimento 2 con la pausa de Redis (~48 s). Una caché no debería tumbar el catálogo. Mejora propuesta: ponerle al cliente de Redis un tiempo límite corto y que, si falla, la API consulte directamente la base de datos (ToDo 2.2 y 2.3), y a futuro un Redis con alta disponibilidad (Sentinel).


### Punto de entrada presentation-entry

Es un único contenedor Nginx que recibe todo el tráfico y reparte hacia la IP virtual de presentación; su caída es una caída total (F19, no medido por tiempo; es una limitación conocida de Docker Desktop, con un solo puerto publicado). Tampoco lo vigila Nagios.


### Comportamiento del HAProxy en pausa frente a detenido

Con `stop` o `kill` la IP virtual cambia al respaldo y la caída es de ~1 s (F1). Con `pause` (F3 y F7) la IP **no** cambia y las peticiones se quedan sin respuesta de 27 a 30 s, hasta reanudar el contenedor. Con el HAProxy pausado el puerto sigue aceptando conexiones, el chequeo de Keepalived (`nc -z`, que se ve en los registros de HAProxy como una conexión desde 127.0.0.1 cada 2 segundos que no envía ninguna petición) lo da por sano y el respaldo no toma la IP. En el registro de las pruebas la IP aparece como «ninguno» porque el contenedor pausado no se puede consultar y el respaldo tampoco la tiene. Mejora propuesta: que el chequeo de Keepalived haga una petición HTTP real al HAProxy con un tiempo límite, no solo comprobar el puerto.


### Reinicio de Keepalived tras reparar un HAProxy

Es necesario. Keepalived comparte la red del contenedor de HAProxy (`network_mode: service:`); si el HAProxy se detuvo y volvió, Keepalived queda pegado a la red anterior. En la primera tanda, el contenedor application-keepalived-backup quedó en un bucle («daemon is already running») que `checks.sh` reportó como contenedor caído. Se resuelve recreándolo con `docker compose up -d --force-recreate --no-deps`.


### Galera y ProxySQL (nodo principal de escritura)

- **Lectura y escritura separadas.** Con ProxySQL las escrituras van al grupo 10 (galera1 con peso 1000, galera2 y galera3 de respaldo) y las lecturas al grupo 20 (los tres nodos). Las estadísticas lo comprobaron: en la verificación base galera1 atendió 1 consulta de escritura y las lecturas se repartieron casi por igual (13,351; 13,466 y 13,323).
- **Si cae galera1 el servicio sigue** (F15, ~4 s de caída), porque ProxySQL manda las escrituras a galera2 o galera3. Antes de ProxySQL, con `DB_HOST=galera1`, era un punto único de falla.
- **galera1 es un nodo especial.** Está configurado para arrancar como nodo principal (`MARIADB_GALERA_CLUSTER_BOOTSTRAP: "yes"`). Si cae mientras galera2 y galera3 siguen vivos, no puede volver: queda con `safe_to_bootstrap=0` y falla al arrancar. Para reincorporarlo hay que arrancarlo con bootstrap desactivado (se usó `lab/galera1-rejoin.yml`). No se debe usar `MARIADB_GALERA_FORCE_SAFETOBOOTSTRAP`, que puede perder transacciones. Un reinicio completo funciona si galera1 es el último en apagarse (Experimento 4).
- **ProxySQL no readmite solo a los nodos que vuelven.** Después de caer y volver un nodo de Galera, los respaldos de escritura (galera2 y galera3 en el grupo 10) quedaron en `SHUNNED` hasta que se refrescó la configuración de ProxySQL, porque con tan poca escritura no hay tráfico que los rehabilite. Se resuelve con un refresco que simula un cambio (sumar y restar 1 a `max_connections` y cargar a runtime). Si en ese estado cayera galera1, las escrituras no tendrían a dónde ir.


### Cuello de botella en la presentación y agotamiento de puertos (502 bajo carga sostenida)

La prueba de resistencia dio 10.03 % de errores, todos `502 Bad Gateway`, con una distribución pareja durante los 20 minutos. Se investigó así:

- La misma ruta con ApacheBench (hasta 400 usuarios) y con Siege (hasta 10 minutos) no dio errores, y JMeter apuntado a cada capa durante 30 s tampoco (0 % de errores en las cinco capas: 1,590 req/s en un nodo web, 2,446 en el HAProxy de presentación, 8,434 en un nodo de API, 8,676 en el HAProxy de aplicación y 1,827 en todo el camino).
- Al repetir JMeter 5 minutos con la misma carga sí reaparecieron: 8,206 errores de 232,507 peticiones (3.53 %) y el rendimiento promedio fue de unos 700 a 775 req/s, la mitad que en la prueba corta.
- Los 502 aparecen en los registros de los tres nodos web casi por igual (5,484; 5,476 y 5,482), con el mismo mensaje del Nginx: `connect() to 172.31.0.250:8080 failed (99: Address not available)`. Es decir, los nodos web no consiguen abrir una conexión nueva hacia la IP virtual de aplicación.

**Explicación más probable, no verificada directamente.** Cada nodo web abre una conexión nueva hacia la API por cada petición y la cierra. Cada conexión cerrada ocupa su puerto local unos 60 s (estado TIME_WAIT) y Linux ofrece unos 28,000 puertos locales por destino, así que cada nodo puede abrir unas 470 conexiones por segundo (unos 1,400 req/s en total con tres nodos). Esto concuerda con todos los datos: Siege rindió 1,199 y 1,288 req/s (por debajo del techo) sin errores; JMeter intentó 1,500 a 1,800 req/s (por encima) y fracasó; y en las pruebas de 30 s no alcanza a llenarse la tabla de puertos. Además, las peticiones exitosas de la prueba larga fueron de unas 1,380 por segundo, justo en el techo calculado.

**Mejoras propuestas para Emiliano.** Activar conexiones persistentes de Nginx hacia la API: en el bloque `upstream` agregar `keepalive 64;` y, en el `location`, `proxy_http_version 1.1;` y `proxy_set_header Connection "";`. Como alternativa que solo duplica el techo, ampliar el rango de puertos de los contenedores web con `sysctls: net.ipv4.ip_local_port_range: "1024 65535"`. No se aplicó ni probó ningún cambio, para no modificar archivos del repositorio.


### Otros

- **Todo en un solo equipo.** Las pruebas demuestran redundancia lógica entre contenedores; la caída del equipo completo no es tolerable.
- **Muestras pequeñas.** Cada prueba corrió una sola vez y las pruebas de failover tienen una muestra de 55 a 95 peticiones, con una precisión de ±1 s en la caída.
- **Ocho escenarios sin medición válida** (F2, F5, F6, F8, F11, F13, F18 y F19) por tiempo; para los cuatro de balanceadores el registro sí muestra que la IP pasó al respaldo.
- **El Experimento 1 está medido solo en las rondas 1 a 4** (ver su salvedad).
- **Las cifras de ProxySQL dependen de la configuración** `docker-compose.override.yml`, que no forma parte del repositorio original de Emiliano.


## 7. Conclusiones

El sistema cumple el objetivo básico de alta disponibilidad: ante la caída de cualquier componente individual (un nodo web, un nodo de API, un HAProxy, un nodo de Galera o de MongoDB, incluido galera1 gracias a ProxySQL) el servicio sigue y la pérdida es de entre 0 y 3 peticiones durante 1 a 4 segundos. Los reinicios son automáticos: tras un apagado ordenado (55 s), el arranque con `start.sh` deja el sistema sano en unos 50 s sin pasos manuales.

Las limitaciones, de mayor a menor gravedad:

- **Redis** no está tratado como una caché opcional: su caída o pausa deja sin respuesta a la API de 30 a 48 s.
- **Los 502 bajo carga sostenida** (más de ~1,400 req/s durante más de un minuto) por agotamiento de puertos entre los nodos web y la API. Es el límite real de capacidad del sistema, más bajo que lo que miden las pruebas cortas.
- **El HAProxy en pausa** no activa el failover de Keepalived, porque su chequeo solo comprueba el puerto.
- **galera1 es un nodo especial** que no puede volver a unirse sin intervención, y **ProxySQL no readmite a los nodos** que vuelven sin refrescar su configuración.
- **Nagios** tarda hasta unos 14 minutos en confirmar una falla y no vigila ProxySQL, Keepalived, las IP virtuales ni el punto de entrada.
- **presentation-entry** es un único punto de falla.

Los cambios con mejor relación esfuerzo-beneficio son: conexiones persistentes de Nginx hacia la API, tiempo límite y alternativa a la base de datos en el cliente de Redis, un chequeo HTTP real en Keepalived, y revisiones de Nagios más frecuentes con monitoreo de ProxySQL y de Keepalived.


## Apéndice A. Incidentes durante las pruebas y correcciones

Estos incidentes explican por qué algunas corridas no son válidas y qué se hizo para corregirlas.

| Incidente | Causa | Corrección |
|---|---|---|
| Nagios respondía 401 | El archivo .env conservaba la contraseña de plantilla y la imagen tenía otra en su archivo de usuarios | Se actualizó la contraseña de `nagiosadmin` dentro del contenedor con `htpasswd` |
| Siege no instalaba en la imagen de herramientas | La imagen basada en Alpine 3.21 no tiene el paquete | La imagen `lab-tools` se basó en Debian |
| La sonda reportaba 0 % de disponibilidad | El curl de Windows no podía escribir en `/tmp` ni en `/dev/null` (error 23) y la sonda lo tomaba como petición fallida | La sonda ahora lee la salida estándar. Quedaron inválidas las cifras de los 19 failover, de los Experimentos 1 y 2 (primera corrida) y de la primera prueba de pico, que se repitieron |
| application-keepalived-backup en bucle | Keepalived comparte la red del HAProxy y quedó pegado a la red anterior | `--force-recreate --no-deps`, que los scripts ya hacen |
| galera1 no volvía a unirse | `safe_to_bootstrap=0` porque cayó con galera2 y galera3 vivos | `lab/galera1-rejoin.yml` (bootstrap desactivado) y la regla de usar `--no-deps` |
| ProxySQL con nodos en SHUNNED | ProxySQL no readmite a los nodos que vuelven cuando casi no hay escrituras | Refresco de `max_connections` y carga a runtime, automático en los scripts |
| Aviso de «Galera/MongoDB no volvieron a 3 nodos» en el caos | Falso negativo en la forma de contar los miembros de MongoDB | Se reutilizó la comprobación que ya funcionaba en `checks.sh` |
| Contenedores que no volvían tras un kill | `docker compose start` no los recuperaba siempre | `up -d --no-deps` con hasta 3 reintentos |
| La sonda del caos terminaba antes que el experimento | Duración fija calculada sin las esperas de Galera y MongoDB | Tope de duración mayor; la sonda se detiene sola al terminar las rondas |
| Prueba de base de datos con error de certificado | El cliente de MariaDB 11 exige TLS verificado y ProxySQL usa un certificado propio | Se desactiva la verificación en `mysqlslap` (el script prueba las variantes de la opción) |

Evidencia de las corridas no válidas por el error de la sonda: la primera ejecución del Experimento 1 y del Experimento 2 (figuras 24 y 25) reportó 0.00 % de disponibilidad con todas las peticiones fallidas durante todo el experimento, y la primera prueba de pico (figura 26) también, aunque ApacheBench mostraba 0 fallos. Esos números describen el error de la herramienta de medición y no al sistema.

*Captura (figura 24 del documento Word): Primera ejecución del Experimento 1: 0.00 % de disponibilidad (corrida no válida).*

*Captura (figura 25 del documento Word): Primera ejecución del Experimento 2: 0.00 % de disponibilidad (corrida no válida).*

*Captura (figura 26 del documento Word): Primera prueba de pico: ApacheBench sin fallos, pero la sonda marcó todas las peticiones como fallidas (corrida no válida). A la derecha, stats.sh.*

*Captura (figura 27 del documento Word): Primera ejecución de la prueba de base de datos, con el error de certificado del cliente.*
