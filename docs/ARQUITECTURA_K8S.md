# Arquitectura en Kubernetes (K3s)

```mermaid
flowchart LR
    subgraph gh[GitHub]
      repo[(Repositorio)] --> ci[Actions: ci / release / terraform]
      ci --> ghcr[(GHCR: imagenes firmadas + SBOM)]
    end
    tofu[OpenTofu en la laptop] -->|SSH: instala K3s, bootstrap de Flux| cluster
    subgraph cluster["Cluster K3s: k3s-vm1, k3s-vm2 (PC, cable) y k3s-laptop (Wi-Fi)"]
      flux[FluxCD] -->|sincroniza Git| apps
      mlb[MetalLB IP virtual] --> traefik[Traefik Ingress + TLS cert-manager]
      traefik --> web[store-web x3 Nginx+OTel]
      web --> api[store-api x3]
      api --> proxysql[ProxySQL x2] --> galera[(MariaDB Galera x3)]
      api --> redis[(Redis 1+2 con Sentinel x3)]
      api --> mongo[(MongoDB replica set x3)]
      api -->|reviews.created, catalog.*| mq[[RabbitMQ x3 colas quorum]]
      mq --> worker[store-worker x2] --> mongo
      worker --> redis
      web & api & worker -->|OTLP| otelgw[OTel Collector gateway]
      agent[OTel agent DaemonSet: logs y metricas de nodo] --> otelgw
      otelgw --> lgtm[Grafana + Loki + Tempo + Prometheus]
    end
    ghcr -. imagen nueva .-> flux
    nagios[Nagios externo en la PC] --> mlb
    user[Navegador] -->|tienda.lab| mlb
```

| Antes (Compose, un solo host) | Ahora (K3s, 3 nodos en 2 computadoras) |
|---|---|
| HAProxy + Keepalived (VIP 172.30.0.250 dentro de Docker) | MetalLB (IP real de la LAN) + Traefik Ingress con TLS |
| 3 contenedores web y 3 de API fijos | Deployments con 3 replicas, HPA hasta 6, PDB y reparto entre nodos |
| `DB_HOST=galera1` / ProxySQL de una instancia | MariaDB Operator (Galera con recuperacion automatica) + ProxySQL x2 |
| MongoDB 1 instancia (profe) / rs0 manual | MongoDB Controllers for Kubernetes: replica set de 3 |
| Redis 1 instancia | Redis Operator: 1 maestro + 2 replicas + 3 Sentinels |
| Resenas sincronas | RabbitMQ (3 nodos, colas quorum) + worker, idempotencia, reintentos y DLQ |
| Cabecera `X-Request-Trace` | OpenTelemetry (navegador, Nginx, API, worker, AMQP) + Grafana LGTM |
| Nagios dentro del stack | Nagios externo (caja negra) + alertas de Grafana con SLO |
| `.env` con contrasenas | SOPS + age (cifradas en Git), usuarios de minimo privilegio |
| `docker compose up` a mano | GitOps: OpenTofu crea el cluster, Flux aplica todo desde Git, Actions construye y firma |

Docker Compose sigue siendo el entorno de desarrollo local (`docker compose up --build`).
