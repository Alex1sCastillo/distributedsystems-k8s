FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends bash curl apache2-utils siege ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && (siege.config >/dev/null 2>&1 || true)
WORKDIR /lab
