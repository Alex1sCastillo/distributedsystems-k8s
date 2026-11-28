import assert from "node:assert/strict";
import { test } from "node:test";
import { CHEAPEST_KEY, CatalogCache, readCheapest } from "../src/cache.js";
import { FakePool, FakeRedis, products } from "./fakes.js";

const make = () => {
  const redis = new FakeRedis();
  const pool = new FakePool();
  const cache = new CatalogCache({ client: redis, ttlSeconds: 60, timeoutMs: 50, lockMs: 1000, waitMs: 300 });
  const loadFromDb = async () => (await pool.execute("SELECT id, sku"))[0];
  return { redis, pool, cache, loadFromDb };
};

test("miss then hit: only the first request reaches MariaDB", async () => {
  const { pool, cache, loadFromDb } = make();
  const first = await readCheapest({ cache, loadFromDb, trace: [] });
  const second = await readCheapest({ cache, loadFromDb, trace: [] });
  assert.deepEqual(first, products);
  assert.deepEqual(second, products);
  assert.equal(pool.queries, 1);
});

test("stampede: 20 concurrent misses produce a single database query", async () => {
  const { pool, cache, loadFromDb } = make();
  const slowLoad = async () => {
    await new Promise((resolve) => setTimeout(resolve, 100));
    return loadFromDb();
  };
  await Promise.all(Array.from({ length: 20 }, () => readCheapest({ cache, loadFromDb: slowLoad, trace: [] })));
  assert.equal(pool.queries, 1);
});

test("hung Redis degrades to the database instead of blocking", async () => {
  const { redis, pool, cache, loadFromDb } = make();
  redis.down = true;
  const started = Date.now();
  const result = await readCheapest({ cache, loadFromDb, trace: [] });
  assert.deepEqual(result, products);
  assert.ok(Date.now() - started < 1000);
  assert.equal(pool.queries, 1);
});

test("invalidation only removes catalog keys", async () => {
  const { redis, cache } = make();
  await redis.set(CHEAPEST_KEY, "[]");
  await redis.set("other:key", "keep");
  const removed = await cache.invalidateCatalog();
  assert.equal(removed, 1);
  assert.equal(await redis.get("other:key"), "keep");
});
