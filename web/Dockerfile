# Imagen web para Kubernetes. Se construye desde la raiz del repo:
#   docker build -f web/Dockerfile -t store-web .
# (Compose sigue usando nginx:alpine con los archivos montados; esta imagen no lo afecta.)
FROM node:22.23.5-alpine3.24 AS build
WORKDIR /src
COPY web/package.json web/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY web/build.mjs ./
COPY web/src ./src
COPY web/public ./public
RUN npm run build

# Nginx oficial con el modulo de OpenTelemetry (ngx_otel_module). Corre sin root (uid 101) y con el
# sistema de archivos de solo lectura: nginx.conf manda el pid y los temporales a /tmp (emptyDir).
FROM nginx:1.30.8-alpine-otel
RUN rm -f /etc/nginx/conf.d/default.conf
COPY web/k8s/nginx.conf /etc/nginx/nginx.conf
COPY --from=build /src/dist /usr/share/nginx/html
USER 101:101
EXPOSE 8080
