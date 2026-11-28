# Runbook: atraso en la cola de resenas (queue backlog)

Sintoma: alerta "RabbitMQ: reviews.created con mas de 100 mensajes" o "sin consumidores".

1. Mira la cola: Grafana, dashboard "Tienda - Datos y colas", o
   `kubectl -n messaging exec rabbitmq-server-0 -- rabbitmqctl list_queues name messages consumers`.
2. Revisa los workers: `kubectl -n store get pods -l app.kubernetes.io/name=store-worker` y sus logs
   `kubectl -n store logs deploy/store-worker --tail=50`.
3. Si estan vivos pero no alcanzan, escala: `kubectl -n store scale deploy/store-worker --replicas=4`
   (y sube `replicas` en `deploy/base/worker.yaml` si debe ser permanente).
4. Si fallan por MongoDB (errores "not primary", timeouts), revisa el replica set (runbook perdida-de-nodo).
5. Mensajes en `reviews.dlq`: son resenas que fallaron 5 veces o eran invalidas. Revisalos en la consola de
   RabbitMQ (`kubectl -n messaging port-forward svc/rabbitmq 15672`) y, si el problema ya se corrigio,
   muevelos de nuevo a `reviews.created` con la accion "Move messages" (plugin shovel) o reenvialos.
