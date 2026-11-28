// Configuracion 12-factor: todo sale de variables de entorno, nada de hosts fijos en el codigo.
// Funciona igual en Docker Compose (variables antiguas) y en Kubernetes (variables nuevas).
import os from "node:os";

export class ConfigError extends Error {}

export function loadConfig(env = process.env) {
  const required = (name) => {
    const value = env[name];
    if (value === undefined || value === "") {
      throw new ConfigError(`Missing required environment variable: ${name}`);
    }
    return value;
  };
  const number = (name, fallback) => {
    const value = env[name];
    if (value === undefined || value === "") return fallback;
    const parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new ConfigError(`${name} must be a number, got "${value}"`);
    return parsed;
  };
  const bool = (name, fallback) => {
    const value = env[name];
    if (value === undefined || value === "") return fallback;
    return ["1", "true", "yes", "on"].includes(String(value).toLowerCase());
  };
  const list = (value) =>
    String(value)
      .split(",")
      .map((item) => item.trim())
      .filter(Boolean);

  // MongoDB: MONGO_HOSTS="h1:27017,h2:27017,h3:27017" (replica set) o MONGO_HOST/MONGO_PORT (Compose).
  const mongoHosts = env.MONGO_HOSTS
    ? list(env.MONGO_HOSTS)
    : [`${required("MONGO_HOST")}:${number("MONGO_PORT", 27017)}`];

  // Redis: REDIS_SENTINELS="host:26379" activa el modo Sentinel; si no, REDIS_HOST/REDIS_PORT.
  const sentinels = env.REDIS_SENTINELS
    ? list(env.REDIS_SENTINELS).map((entry) => {
        const [host, port] = entry.split(":");
        return { host, port: Number(port || 26379) };
      })
    : [];

  const otelEnabled = Boolean(env.OTEL_SERVICE_NAME);

  return {
    port: number("PORT", 8080),
    nodeName: env.NODE_NAME || env.APPLICATION_NODE || os.hostname(),
    // La cabecera X-Request-Trace solo existe para la interfaz antigua de Compose.
    legacyTraceHeader: bool("LEGACY_TRACE_HEADER", !otelEnabled),
    db: {
      host: required("DB_HOST"),
      port: number("DB_PORT", 3306),
      database: required("DB_NAME"),
      user: required("DB_USER"),
      password: required("DB_PASSWORD"),
      poolSize: number("DB_POOL_SIZE", 10),
      connectTimeoutMs: number("DB_CONNECT_TIMEOUT_MS", 3000),
    },
    mongo: {
      hosts: mongoHosts,
      database: required("MONGO_DB"),
      user: required("MONGO_USER"),
      password: required("MONGO_PASSWORD"),
      authSource: env.MONGO_AUTH_SOURCE || "admin",
      replicaSet: env.MONGO_REPLICA_SET || "",
      timeoutMs: number("MONGO_TIMEOUT_MS", 3000),
    },
    redis: {
      sentinels,
      masterName: env.REDIS_MASTER_NAME || "myMaster",
      host: sentinels.length ? "" : required("REDIS_HOST"),
      port: number("REDIS_PORT", 6379),
      password: env.REDIS_PASSWORD || undefined,
      timeoutMs: number("REDIS_TIMEOUT_MS", 300),
    },
    cache: {
      ttlSeconds: number("CACHE_TTL_SECONDS", 60),
      lockMs: number("CACHE_LOCK_MS", 5000),
      waitMs: number("CACHE_WAIT_MS", 1200),
    },
    amqp: env.AMQP_HOST
      ? {
          host: env.AMQP_HOST,
          port: number("AMQP_PORT", 5672),
          user: required("AMQP_USER"),
          password: required("AMQP_PASSWORD"),
          vhost: env.AMQP_VHOST || "/",
          exchange: env.AMQP_EXCHANGE || "store.events",
          confirmTimeoutMs: number("AMQP_CONFIRM_TIMEOUT_MS", 3000),
        }
      : null,
  };
}

export const amqpUrl = (amqp) =>
  `amqp://${encodeURIComponent(amqp.user)}:${encodeURIComponent(amqp.password)}@${amqp.host}:${amqp.port}/${encodeURIComponent(amqp.vhost)}`;

export const mongoUrl = (mongo) => {
  const params = new URLSearchParams({ authSource: mongo.authSource });
  if (mongo.replicaSet) params.set("replicaSet", mongo.replicaSet);
  return `mongodb://${mongo.hosts.join(",")}/${encodeURIComponent(mongo.database)}?${params.toString()}`;
};
