import { CatalogCache } from "./src/cache.js";
import { createMongo, createPool, createRedis } from "./src/clients.js";
import { loadConfig } from "./src/config.js";
import { Publisher } from "./src/publisher.js";
import { createApp } from "./src/server.js";
import { log, sleep } from "./src/util.js";

const config = loadConfig();
const state = { started: false, shuttingDown: false };

const pool = createPool(config.db);
const mongo = createMongo(config.mongo);
const redis = createRedis(config.redis);
const publisher = config.amqp ? new Publisher(config.amqp) : null;
const cache = new CatalogCache({
  client: redis,
  ttlSeconds: config.cache.ttlSeconds,
  timeoutMs: config.redis.timeoutMs,
  lockMs: config.cache.lockMs,
  waitMs: config.cache.waitMs,
});

// Conecta reintentando: en Kubernetes las dependencias pueden tardar en estar listas.
const connectWithRetry = async (name, fn) => {
  for (let attempt = 1; ; attempt += 1) {
    try {
      await fn();
      log("info", `${name} connected`);
      return;
    } catch (error) {
      log("warn", `${name} not ready`, { attempt, error: error.message });
      await sleep(Math.min(1000 * attempt, 10000));
    }
  }
};

const mongoDb = mongo.db(config.mongo.database);
const reviews = mongoDb.collection("product_reviews");
const server = createApp({ config, pool, mongoDb, reviews, cache, publisher, state });

server.listen(config.port, "0.0.0.0", () => log("info", "store-catalog-api listening", { port: config.port, node: config.nodeName }));

// MongoDB y Redis conectan en segundo plano: si no estan, la API arranca igual.
// Las resenas fallan con 503 mientras MongoDB no este; el catalogo sigue funcionando desde MariaDB.
void connectWithRetry("mongodb", () => mongo.connect());
redis.connect().then(
  () => log("info", "redis connected"),
  (error) => log("warn", "redis not available at startup", { error: error.message }),
);
// MariaDB si es necesaria para estar "listo" (readinessProbe).
await connectWithRetry("mariadb", () => pool.query("SELECT 1"));
if (publisher) await publisher.start();
state.started = true;

const shutdown = () => {
  if (state.shuttingDown) return;
  state.shuttingDown = true;
  log("info", "shutting down");
  // Primero deja de estar "listo" para que el Service saque el pod, luego cierra.
  setTimeout(() => {
    server.close(() => {
      void Promise.allSettled([pool.end(), mongo.close(), (redis.close ? redis.close() : redis.quit()), publisher?.close()]).then(() =>
        process.exit(0),
      );
    });
  }, 5000);
};
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
