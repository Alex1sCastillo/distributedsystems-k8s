import assert from "node:assert/strict";
import { test } from "node:test";
import { amqpUrl, loadConfig, mongoUrl } from "../src/config.js";

const base = {
  DB_HOST: "proxysql",
  DB_NAME: "store",
  DB_USER: "store_app",
  DB_PASSWORD: "secret",
  MONGO_DB: "store_reviews",
  MONGO_USER: "store_app",
  MONGO_PASSWORD: "secret",
};

test("Compose style variables still work", () => {
  const config = loadConfig({ ...base, MONGO_HOST: "mongodb", REDIS_HOST: "redis", APPLICATION_NODE: "app1" });
  assert.deepEqual(config.mongo.hosts, ["mongodb:27017"]);
  assert.equal(config.redis.host, "redis");
  assert.equal(config.nodeName, "app1");
  assert.equal(config.amqp, null);
  assert.equal(config.legacyTraceHeader, true);
});

test("Kubernetes style variables enable sentinel, replica set and AMQP", () => {
  const config = loadConfig({
    ...base,
    MONGO_HOSTS: "m-0:27017, m-1:27017,m-2:27017",
    MONGO_REPLICA_SET: "store-mongo",
    REDIS_SENTINELS: "redis-sentinel:26379",
    AMQP_HOST: "rabbitmq",
    AMQP_USER: "store",
    AMQP_PASSWORD: "p@ss/word",
    OTEL_SERVICE_NAME: "store-api",
  });
  assert.equal(config.mongo.hosts.length, 3);
  assert.deepEqual(config.redis.sentinels, [{ host: "redis-sentinel", port: 26379 }]);
  assert.equal(config.legacyTraceHeader, false);
  assert.match(amqpUrl(config.amqp), /^amqp:\/\/store:p%40ss%2Fword@rabbitmq:5672\/%2F$/);
  assert.match(mongoUrl(config.mongo), /replicaSet=store-mongo/);
});

test("missing variables fail fast with a clear message", () => {
  assert.throws(() => loadConfig({}), /Missing required environment variable/);
});
