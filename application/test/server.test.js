import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import { CatalogCache } from "../src/cache.js";
import { createApp } from "../src/server.js";
import { FakeCollection, FakePool, FakePublisher, FakeRedis } from "./fakes.js";

const config = { nodeName: "api-test", legacyTraceHeader: true };
let base;
let server;
const pool = new FakePool();
const redis = new FakeRedis();
const reviews = new FakeCollection();
const publisher = new FakePublisher();
const state = { started: true, shuttingDown: false };

before(async () => {
  const cache = new CatalogCache({ client: redis, ttlSeconds: 60, timeoutMs: 50, lockMs: 1000, waitMs: 200 });
  const mongoDb = { command: async () => ({ ok: 1 }) };
  server = createApp({ config, pool, mongoDb, reviews, cache, publisher, state });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(() => server.close());

test("healthz and readyz", async () => {
  assert.equal((await fetch(`${base}/healthz`)).status, 200);
  assert.equal((await fetch(`${base}/readyz`)).status, 200);
  pool.down = true;
  assert.equal((await fetch(`${base}/readyz`)).status, 503);
  pool.down = false;
});

test("catalog is served and traced", async () => {
  const response = await fetch(`${base}/products/cheapest`);
  assert.equal(response.status, 200);
  assert.equal((await response.json()).length, 2);
  assert.match(response.headers.get("x-request-trace"), /api-test/);
  assert.equal(response.headers.get("x-cache"), "miss");
  const again = await fetch(`${base}/products/cheapest`);
  assert.equal(again.headers.get("x-cache"), "hit");
});

test("review is queued with an idempotency key when RabbitMQ is up", async () => {
  const response = await fetch(`${base}/products/ST-001/reviews`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ reviewer: "Ana", rating: 5, comment: "Muy buena" }),
  });
  assert.equal(response.status, 202);
  const body = await response.json();
  assert.equal(body.status, "queued");
  assert.equal(publisher.messages.at(-1).routingKey, "reviews.created");
  assert.equal(publisher.messages.at(-1).payload.idempotencyKey, body.idempotencyKey);
});

test("review falls back to a direct write when RabbitMQ is down", async () => {
  publisher.connected = false;
  const key = "0b8f1c5e-7d3a-4b9e-9f1a-2c3d4e5f6a7b";
  const send = () =>
    fetch(`${base}/products/ST-001/reviews`, {
      method: "POST",
      headers: { "content-type": "application/json", "idempotency-key": key },
      body: JSON.stringify({ reviewer: "Luis", rating: 4, comment: "Bien" }),
    });
  assert.equal((await send()).status, 201);
  assert.equal((await send()).status, 201);
  assert.equal(reviews.docs.filter((doc) => doc.idempotencyKey === key).length, 1);
  publisher.connected = true;
});

test("validation errors and unknown products", async () => {
  const bad = await fetch(`${base}/products/ST-001/reviews`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ reviewer: "", rating: 9 }),
  });
  assert.equal(bad.status, 400);
  const missing = await fetch(`${base}/products/NOPE/reviews`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ reviewer: "Ana", rating: 5, comment: "x" }),
  });
  assert.equal(missing.status, 404);
});

test("price change publishes catalog.changed", async () => {
  const response = await fetch(`${base}/admin/products/ST-002/price`, {
    method: "PUT",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ price: 4.99 }),
  });
  assert.equal(response.status, 200);
  assert.equal(publisher.messages.at(-1).routingKey, "catalog.changed");
});
