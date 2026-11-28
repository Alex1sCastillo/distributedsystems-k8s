# Runbook: desplegar una version nueva

1. Haz los cambios en una rama y abre un Pull Request. El workflow `ci` debe quedar en verde
   (pruebas, construccion de imagenes, Trivy, OpenTofu y kubeconform).
2. Haz merge a `main`. El workflow `release` publica `ghcr.io/<usuario>/store-*:main-<sha>-<fecha>`, el SBOM y la firma.
3. En 5 a 10 minutos Flux detecta la etiqueta nueva y hace un commit `deploy(dev): actualiza imagenes`.
4. Verifica:
   ```bash
   flux get images policy
   kubectl -n store rollout status deploy/store-api
   kubectl -n store get pods -o wide
   curl -s http://tienda.lab/api/ | jq
   ```
5. Promover a prod: Pull Request de `main` a `release` cambiando las etiquetas en `deploy/overlays/prod`
   a la version (tag `vX.Y.Z`) ya probada en dev. La aprobacion del PR es la puerta de promocion.
