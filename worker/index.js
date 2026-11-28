// Worker: consume reviews.created, catalog.changed y catalog.refresh.
import { createServer } from "node:http";
import amqp from "amqplib";
import { MongoClient } from "mongodb";
import mysql from "mysql2/promise";
import { createClient, createSentinel } from "redis";
import { MAX_ATTEMPTS, handleReview, invalidateCatalog, refreshCatalog } from "./src/handlers.js";

const env = process.env;
const required = (name) => {
  if (!env[name]) throw new Error(`Missing required environment variable: ${name}`);
  return env[name];
};
const log = (level, message, extra = {}) =>
  console[level === "error" ? "error" : "log"](JSON.stringify({ time: new Date().toISOString(), level, message, ...extra }));
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const state = { consuming: false };
const ttlSeconds = Number(env.CACHE_TTL_SECONDS || 60);

const pool = mysql.createPool({
  host: required("DB_HOST"),
  port: Number(env.DB_PORT || 3306),
  database: required("DB_NAME"),
  user: required("DB_USER"),
  password: required("DB_PASSWORD"),
  connectionLimit: Number(env.DB_POOL_SIZE || 4),
  enableKeepAlive: true,
});

const mongoHosts = env.MONGO_HOSTS || `${required("MONGO_HOST")}:${env.MONGO_PORT || 27017}`;
const mongoParams = new URLSearchParams({ authSource: env.MONGO_AUTH_SOURCE || "admin" });
if (env.MONGO_REPLICA_SET) mongoParams.set("replicaSet", env.MONGO_REPLICA_SET);
const mongo = new MongoClient(`mongodb://${mongoHosts}/${encodeURIComponent(required("MONGO_DB"))}?${mongoParams}`, {
  auth: { username: required("MONGO_USER"), password: required("MONGO_PASSWORD") },
  serverSelectionTimeoutMS: 5000,
});
const reviews = mongo.db(required("MONGO_DB")).collection("product_reviews");

const redis = env.REDIS_SENTINELS
  ? createSentinel({
      name: env.REDIS_MASTER_NAME || "myMaster",
      sentinelRootNodes: env.REDIS_SENTINELS.split(",").map((entry) => {
        const [host, port] = entry.trim().split(":");
        return { host, port: Number(port || 26379) };
      }),
      nodeClientOptions: { password: env.REDIS_PASSWORD || undefined },
      scanInterval: 5000,
    })
  : createClient({ password: env.REDIS_PASSWORD || undefined, socket: { host: required("REDIS_HOST"), port: Number(env.REDIS_PORT || 6379) } });
redis.on("error", (error) => log("warn", "redis error", { error: error.message }));

const amqpUrl = `amqp://${encodeURIComponent(required("AMQP_USER"))}:${encodeURIComponent(required("AMQP_PASSWORD"))}@${required(
  "AMQP_HOST",
)}:${env.AMQP_PORT || 5672}/${encodeURIComponent(env.AMQP_VHOST || "/")}`;

async function consume() {
  const connection = await amqp.connect(amqpUrl, { clientProperties: { connection_name: `store-worker-${env.NODE_NAME || ""}` } });
  connection.on("error", (error) => log("warn", "amqp connection error", { error: error.message }));
  const channel = await connection.createConfirmChannel();
  await channel.prefetch(Number(env.WORKER_PREFETCH || 10));

  const publishConfirmed = (exchange, routingKey, content, options) =>
    new Promise((resolve, reject) => {
      channel.publish(exchange, routingKey, content, { persistent: true, ...options }, (error) => (error ? reject(error) : resolve()));
    });

  await channel.consume("reviews.created", async (msg) => {
    if (!msg) return;
    const attempt = Number(msg.properties.headers?.["x-attempt"] || 1);
    const result = await handleReview({ body: msg.content.toString(), attempt, collection: reviews });
    try {
      if (result.action === "ack") {
        log("info", "review stored", { messageId: msg.properties.messageId, duplicate: result.duplicate });
      } else if (result.action === "retry") {
        log("warn", "review failed, scheduling retry", { attempt, next: result.routingKey, reason: result.reason });
        await publishConfirmed("store.retry", result.routingKey, msg.content, {
          messageId: msg.properties.messageId,
          contentType: "application/json",
          headers: { ...msg.properties.headers, "x-attempt": result.nextAttempt },
        });
      } else {
        log("error", "review sent to DLQ", { reason: result.reason, attempt, maxAttempts: MAX_ATTEMPTS });
        await publishConfirmed("store.dlx", "reviews.created", msg.content, {
          messageId: msg.properties.messageId,
          contentType: "application/json",
          headers: { ...msg.properties.headers, "x-dlq-reason": result.reason },
        });
      }
      channel.ack(msg);
    } catch (error) {
      // Si no se pudo reprogramar, se devuelve el mensaje a la cola (no se pierde).
      log("error", "could not route message, requeueing", { error: error.message });
      channel.nack(msg, false, true);
    }
  });

  await channel.consume("catalog.changed", async (msg) => {
    if (!msg) return;
    try {
      const removed = await invalidateCatalog(redis);
      await publishConfirmed("store.events", "catalog.refresh", Buffer.from(JSON.stringify({ reason: "catalog.changed" })), {
        contentType: "application/json",
      });
      log("info", "catalog cache invalidated", { removed });
      channel.ack(msg);
    } catch (error) {
      log("warn", "cache invalidation failed, requeueing", { error: error.message });
      await sleep(1000);
      channel.nack(msg, false, true);
    }
  });

  // Cola con "single active consumer": solo un worker la atiende a la vez (anti-estampida).
  await channel.consume("catalog.refresh", async (msg) => {
    if (!msg) return;
    try {
      const count = await refreshCatalog({ pool, redis, ttlSeconds });
      log("info", "catalog cache refreshed", { products: count });
      channel.ack(msg);
    } catch (error) {
      log("warn", "cache refresh failed, dropping", { error: error.message });
      channel.ack(msg); // un refresco perdido no es grave: el siguiente fallo de cache lo vuelve a pedir
    }
  });

  state.consuming = true;
  log("info", "worker consuming");
  await new Promise((resolve) => connection.on("close", resolve));
  state.consuming = false;
  throw new Error("amqp connection closed");
}

createServer((request, response) => {
  const ok = request.url === "/healthz" || (request.url === "/readyz" && state.consuming);
  response.writeHead(ok ? 200 : 503, { "content-type": "application/json" });
  response.end(JSON.stringify({ consuming: state.consuming }));
}).listen(Number(env.HEALTH_PORT || 8081), "0.0.0.0");

redis.connect().catch((error) => log("warn", "redis not available at startup", { error: error.message }));
for (let attempt = 1; ; attempt += 1) {
  try {
    await mongo.connect();
    await reviews.createIndex({ idempotencyKey: 1 }, { unique: true, partialFilterExpression: { idempotencyKey: { $type: "string" } } });
    break;
  } catch (error) {
    log("warn", "mongodb not ready", { attempt, error: error.message });
    await sleep(Math.min(attempt * 1000, 10000));
  }
}
for (let attempt = 1; ; attempt += 1) {
  try {
    await consume();
  } catch (error) {
    log("warn", "consumer stopped, reconnecting", { attempt, error: error.message });
    await sleep(Math.min(attempt * 1000, 15000));
  }
}
