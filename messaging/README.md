# Mensajeria (RabbitMQ)

Definiciones versionadas de la topologia y de los mensajes.

| Archivo | Que define |
|---|---|
| `topology.json` | Exchanges, colas (todas *quorum*) y bindings. El Job `rabbitmq-bootstrap` la carga con `POST /api/definitions`. |
| `schemas/*.json` | Esquema JSON de cada mensaje. El worker valida `reviews.created` antes de guardarlo. |

## Flujos

1. **Resenas asincronas**: `POST /api/products/{sku}/reviews` valida, publica `reviews.created` en `store.events`
   y responde `202`. El worker guarda en MongoDB usando `idempotencyKey` (indice unico): un mensaje repetido no
   duplica la resena. Si falla, reintenta con espera creciente (`reviews.created.retry.5s` dos veces y luego
   `reviews.created.retry.30s`); al quinto intento o si el mensaje es invalido va a `reviews.dlq`.
2. **Invalidacion de cache**: `PUT /api/admin/products/{sku}/price` cambia el precio y publica `catalog.changed`;
   el worker borra solo las claves `store:products:*` y publica `catalog.refresh`.
3. **Calentamiento / anti-estampida**: `catalog.refresh` tiene `x-single-active-consumer`, asi que un solo worker
   consulta MariaDB y llena Redis aunque haya muchos fallos de cache al mismo tiempo.

## Cambiar la topologia

Edita `topology.json`, sube el cambio a `main` y Flux vuelve a ejecutar el Job (el ConfigMap cambia de nombre
por el hash). RabbitMQ no permite cambiar argumentos de una cola existente: para eso crea una cola nueva
(por ejemplo `reviews.created.v2`) y migra los consumidores.
