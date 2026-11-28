# Runbook: incidente de seguridad

1. Detectar: alertas de Wazuh (dashboard de Wazuh, nivel >= 10), eventos de auditoria del API server
   (`/var/lib/rancher/k3s/server/logs/audit.log`) o un pod que no cumple Pod Security.
2. Contener: aislar el pod con una NetworkPolicy que niegue todo su trafico y escalar a 0 el Deployment afectado:
   ```bash
   kubectl -n store scale deploy/<nombre> --replicas=0
   ```
3. Rotar secretos comprometidos: `FORCE=1 bash scripts/generate-secrets.sh`, commit y push; luego reinicia
   los pods (`kubectl -n store rollout restart deploy`). Revoca el token de GitHub si se filtro.
4. Verificar imagenes: `cosign verify ghcr.io/<usuario>/store-api@<digest> --certificate-identity-regexp '.*' --certificate-oidc-issuer https://token.actions.githubusercontent.com`.
5. Documentar linea de tiempo, causa y acciones en `docs/incidentes/AAAA-MM-DD.md` (postmortem sin culpables).
