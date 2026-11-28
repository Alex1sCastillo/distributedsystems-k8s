# Runbook: volver a la version anterior (rollback)

La fuente de verdad es Git: un rollback es un `git revert`.

1. Encuentra el commit que trajo el problema (normalmente el ultimo `deploy(dev): actualiza imagenes`):
   ```bash
   git log --oneline -5 -- deploy/overlays/dev
   ```
2. Pausa la automatizacion de imagenes para que no vuelva a subir la version mala:
   ```bash
   flux suspend image update store-dev
   ```
3. Revierte y sube:
   ```bash
   git revert <commit> --no-edit && git push
   flux reconcile kustomization apps --with-source
   ```
4. Cuando el arreglo este publicado, reanuda: `flux resume image update store-dev`.

Emergencia (sin esperar a Git): `kubectl -n store rollout undo deploy/store-api`. Flux lo volvera a dejar como
diga Git en el siguiente ciclo (10 min), asi que haz tambien el revert.
