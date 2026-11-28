// Cache de catalogo sobre Redis con:
//  - claves y TTL definidos (ToDo punto 4),
//  - tiempos de espera cortos y degradacion a base de datos si Redis falla,
//  - proteccion contra estampida: solo quien obtiene el candado consulta MariaDB.
import { metrics } from "@opentelemetry/api";
import { log, sleep, withTimeout } from "./util.js";

export const CACHE_PREFIX = "store:products:";
export const CHEAPEST_KEY = `${CACHE_PREFIX}cheapest:v1`;
export const LOCK_KEY = "store:lock:products:cheapest";

const meter = metrics.getMeter("store-catalog-api");
const cacheRequests = meter.createCounter("store_cache_requests", {
  description: "Consultas a la cache de catalogo por resultado (hit, miss, error)",
});

export class CatalogCache {
  constructor({ client, ttlSeconds, timeoutMs, lockMs, waitMs }) {
    this.client = client;
    this.ttlSeconds = ttlSeconds;
    this.timeoutMs = timeoutMs;
    this.lockMs = lockMs;
    this.waitMs = waitMs;
  }

  async #safe(operation, label) {
    try {
      return await withTimeout(operation(), this.timeoutMs, label);
    } catch (error) {
      cacheRequests.add(1, { result: "error" });
      log("warn", "redis unavailable, degrading to database", { op: label, error: error.message });
      return undefined;
    }
  }

  async get(key = CHEAPEST_KEY) {
    const value = await this.#safe(() => this.client.get(key), "redis.get");
    if (value === undefined) return { status: "error", value: null };
    if (value === null) {
      cacheRequests.add(1, { result: "miss" });
      return { status: "miss", value: null };
    }
    cacheRequests.add(1, { result: "hit" });
    return { status: "hit", value: JSON.parse(value) };
  }

  async set(value, key = CHEAPEST_KEY) {
    return this.#safe(() => this.client.set(key, JSON.stringify(value), { EX: this.ttlSeconds }), "redis.set");
  }

  async acquireLock() {
    const result = await this.#safe(() => this.client.set(LOCK_KEY, "1", { NX: true, PX: this.lockMs }), "redis.lock");
    return result === "OK";
  }

  async releaseLock() {
    await this.#safe(() => this.client.del(LOCK_KEY), "redis.unlock");
  }

  // Borra solo las claves del catalogo (alcance acotado, ToDo punto 4).
  async invalidateCatalog() {
    const removed = await this.#safe(async () => {
      let total = 0;
      for await (const batch of this.client.scanIterator({ MATCH: `${CACHE_PREFIX}*`, COUNT: 100 })) {
        const keys = Array.isArray(batch) ? batch : [batch];
        if (keys.length > 0) total += await this.client.del(keys);
      }
      return total;
    }, "redis.invalidate");
    return removed ?? 0;
  }

  // Espera a que otro proceso (el worker o el poseedor del candado) llene la cache.
  async waitForFill() {
    const deadline = Date.now() + this.waitMs;
    while (Date.now() < deadline) {
      await sleep(100);
      const { status, value } = await this.get();
      if (status === "hit") return value;
      if (status === "error") return null;
    }
    return null;
  }
}

// Lectura del catalogo con proteccion contra estampida.
// loadFromDb: consulta MariaDB. requestRefresh: (opcional) publica catalog.refresh para el worker.
export async function readCheapest({ cache, loadFromDb, requestRefresh, trace }) {
  const first = await cache.get();
  if (first.status === "hit") {
    trace.push("redis (cache hit)");
    return first.value;
  }
  if (first.status === "error") {
    trace.push("redis (no disponible)", "mariadb");
    return loadFromDb();
  }
  trace.push("redis (cache miss)");

  const holder = await cache.acquireLock();
  if (!holder) {
    const filled = await cache.waitForFill();
    if (filled) {
      trace.push("redis (llenada por otro proceso)");
      return filled;
    }
    trace.push("mariadb (respaldo)");
    return loadFromDb();
  }

  try {
    if (requestRefresh) {
      const published = await requestRefresh();
      if (published) {
        trace.push("rabbitmq (catalog.refresh)");
        const filled = await cache.waitForFill();
        if (filled) {
          trace.push("redis (llenada por worker)");
          return filled;
        }
      }
    }
    trace.push("mariadb");
    const products = await loadFromDb();
    await cache.set(products);
    trace.push("redis (cache write)");
    return products;
  } finally {
    await cache.releaseLock();
  }
}
