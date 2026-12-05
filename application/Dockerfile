# Imagen de la API: multi-etapa, minima y sin root.
# Base fijada por version exacta (Dependabot propone las actualizaciones).
FROM node:26.14.0-alpine3.24 AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund && npm cache clean --force

FROM node:26.14.0-alpine3.24
ENV NODE_ENV=production
WORKDIR /app
# npm, npx, corepack y yarn solo sirven para instalar (etapa "deps"). Se quitan de la imagen final:
# traen dependencias propias con CVEs que Trivy reporta, y la API arranca solo con "node".
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack \
           /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
           /opt/yarn-* /usr/local/bin/yarn /usr/local/bin/yarnpkg
COPY --from=deps /app/node_modules ./node_modules
COPY package.json index.js init-db.js ./
COPY src ./src
COPY database ./database
# Usuario sin privilegios que ya trae la imagen oficial (uid/gid 1000), en forma numerica para runAsNonRoot.
USER 1000:1000
EXPOSE 8080
CMD ["node", "index.js"]
