# Runbook: se cayo un nodo

Sintoma: `kubectl get nodes` muestra un nodo `NotReady`; Nagios marca "API de Kubernetes (6443)" en CRITICAL.

1. Con 2 de 3 servidores el cluster sigue (etcd tiene quorum). Comprueba: `kubectl get nodes`.
2. Los pods sin estado (web, API, worker) se reprograman solos en ~5 min (tolerancia de `NotReady`).
   Para acelerarlo: `kubectl delete pod -n store --field-selector spec.nodeName=<nodo> --force --grace-period=0`.
3. Bases de datos: el miembro de Galera, MongoDB, Redis y RabbitMQ de ese nodo queda `Pending` (su volumen
   local vive en ese disco). Los otros dos siguen atendiendo. No borres sus PVC.
4. Recupera el nodo (enciende la VM o `sudo systemctl start k3s` en la laptop). Al volver, los miembros se
   resincronizan solos. Verifica:
   ```bash
   kubectl -n mariadb get mariadb store-galera
   kubectl -n mongodb get mdbc
   kubectl -n messaging get rabbitmqcluster
   ```
5. Si se pierden 2 nodos a la vez: etcd pierde quorum y la API de Kubernetes deja de responder hasta que vuelva
   al menos uno. Las aplicaciones que ya corren en el nodo restante siguen respondiendo mientras tanto.
