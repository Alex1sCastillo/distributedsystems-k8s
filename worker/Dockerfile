# Imagen del worker de colas. Se construye desde la raiz del repo para poder copiar messaging/schemas.
# Base fijada por version exacta (Dependabot propone las actualizaciones).
FROM node:26.14.0-alpine3.24 AS deps
WORKDIR /app
COPY worker/package.json worker/package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund && npm cache clean --force

FROM node:26.14.0-alpine3.24
ENV NODE_ENV=production
WORKDIR /app
# Sin npm/npx/corepack/yarn en la imagen final (solo hacen falta para instalar; Trivy reporta sus CVEs).
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack \
           /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
           /opt/yarn-* /usr/local/bin/yarn /usr/local/bin/yarnpkg
COPY --from=deps /app/node_modules ./node_modules
COPY worker/package.json worker/index.js ./
COPY worker/src ./src
COPY messaging/schemas ./schemas
USER 1000:1000
EXPOSE 8081
CMD ["node", "index.js"]
