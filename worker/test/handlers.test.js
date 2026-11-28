import assert from "node:assert/strict";
import { test } from "node:test";
import { CHEAPEST_KEY, MAX_ATTEMPTS, handleReview, invalidateCatalog, refreshCatalog, retryRoutingKey } from "../src/handlers.js";

const valid = {
  schemaVersion: 1,
  idempotencyKey: "0b8f1c5e-7d3a-4b9e-9f1a-2c3d4e5f6a7b",
  sku: "ST-001",
  reviewer: "Ana",
  rating: 5,
  comment: "Excelente",
  createdAt: "2026-11-24T12:00:00.000Z",
};

class Collection {
  constructor() {
    this.docs = new Map();
    this.fail = false;
  }
  async updateOne(filter, update) {
    if (this.fail) throw new Error("not primary");
    if (this.docs.has(filter.idempotencyKey)) return { upsertedCount: 0 };
    this.docs.set(filter.idempotencyKey, update.$setOnInsert);
    return { upsertedCount: 1 };
  }
}

test("a valid review is stored once even if delivered twice", async () => {
  const collection = new Collection();
  const first = await handleReview({ body: JSON.stringify(valid), attempt: 1, collection });
  const second = await handleReview({ body: JSON.stringify(valid), attempt: 1, collection });
  assert.equal(first.action, "ack");
  assert.equal(second.duplicate, true);
  assert.equal(collection.docs.size, 1);
});

test("invalid messages go straight to the DLQ", async () => {
  const collection = new Collection();
  assert.equal((await handleReview({ body: "{not json", attempt: 1, collection })).action, "dlq");
  const bad = await handleReview({ body: JSON.stringify({ ...valid, rating: 9 }), attempt: 1, collection });
  assert.equal(bad.action, "dlq");
  assert.match(bad.reason, /schema/);
});

test("transient errors retry with backoff and finally go to the DLQ", async () => {
  const collection = new Collection();
  collection.fail = true;
  const r1 = await handleReview({ body: JSON.stringify(valid), attempt: 1, collection });
  assert.deepEqual([r1.action, r1.routingKey, r1.nextAttempt], ["retry", "reviews.created.5s", 2]);
  assert.equal(retryRoutingKey(3), "reviews.created.30s");
  const last = await handleReview({ body: JSON.stringify(valid), attempt: MAX_ATTEMPTS, collection });
  assert.equal(last.action, "dlq");
});

test("cache invalidation and refresh", async () => {
  const data = new Map([[CHEAPEST_KEY, "[]"], ["other", "x"]]);
  const redis = {
    async *scanIterator() {
      yield [...data.keys()].filter((key) => key.startsWith("store:products:"));
    },
    async del(keys) {
      let n = 0;
      for (const key of keys) if (data.delete(key)) n += 1;
      return n;
    },
    async set(key, value) {
      data.set(key, value);
      return "OK";
    },
  };
  assert.equal(await invalidateCatalog(redis), 1);
  const pool = { execute: async () => [[{ sku: "ST-001" }]] };
  assert.equal(await refreshCatalog({ pool, redis, ttlSeconds: 60 }), 1);
  assert.equal(data.get(CHEAPEST_KEY), JSON.stringify([{ sku: "ST-001" }]));
});
