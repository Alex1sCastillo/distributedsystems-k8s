# Informe de implementación — Sistema distribuido de tres capas

## 1. Objetivo
Construir con Docker Compose un sistema de tres capas que permita observar balanceo, redundancia lógica, acceso a datos y monitoreo.

## 2. Implementación
- **Presentación:** `presentation-entry`, HAProxy principal/respaldo con Keepalived y tres nodos Nginx.
- **Aplicación:** HAProxy principal/respaldo con Keepalived y tres instancias Node.js.
- **Datos:** MariaDB Galera de tres nodos, MongoDB replica set `rs0` de tres nodos, Redis y ProxySQL.
- **Supervisión:** Nagios.

La API expone salud, catálogo y operaciones de reseñas. La cabecera `x-request-trace` ayuda a observar el recorrido de una petición.

## 3. Resultados comprobados
| Prueba | Resultado |
|---|---|
| `docker compose config --quiet` | Configuración válida |
| Salud directa de `app1` | HTTP 200 |
| Salud directa de `app2` | HTTP 200 |
| Salud directa de `app3` | HTTP 200 |
| `http://localhost/api/health` | HTTP 200 |
| Traza de petición | Mostró presentación, nodo web, aplicación y servicios de datos |
| Prueba previa de Galera | Un nodo pudo detenerse manteniendo el clúster en estado primario; después se reincorporó |
| Prueba previa de MongoDB | Otro miembro asumió el rol primario; el nodo reiniciado volvió al replica set |

## 4. Conclusión
Las respuestas HTTP 200 de los tres nodos de API y de la ruta integrada confirman que la API y el recorrido principal están operativos. Las pruebas de base de datos realizadas previamente demostraron recuperación ante la caída de un miembro.

## 5. Ejecución
```bash
docker compose config --quiet
docker compose up -d --build
docker compose ps
curl -i --max-time 10 http://localhost/api/health
curl -i --max-time 10 http://localhost/api/products/cheapest
```

