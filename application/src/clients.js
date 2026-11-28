import { MongoClient } from "mongodb";
import mysql from "mysql2/promise";
import { createClient, createSentinel } from "redis";
import { mongoUrl } from "./config.js";
import { log } from "./util.js";

export const createPool = (db) =>
  mysql.createPool({
    host: db.host,
    port: db.port,
    database: db.database,
    user: db.user,
    password: db.password,
    waitForConnections: true,
    connectionLimit: db.poolSize,
    connectTimeout: db.connectTimeoutMs,
    enableKeepAlive: true,
  });

export const createMongo = (mongo) =>
  new MongoClient(mongoUrl(mongo), {
    auth: { username: mongo.user, password: mongo.password },
    serverSelectionTimeoutMS: mongo.timeoutMs,
    connectTimeoutMS: mongo.timeoutMs,
  });

// Redis en modo Sentinel (Kubernetes) o directo (Compose).
export const createRedis = (redis) => {
  const client = redis.sentinels.length
    ? createSentinel({
        name: redis.masterName,
        sentinelRootNodes: redis.sentinels,
        nodeClientOptions: { password: redis.password, socket: { connectTimeout: 2000 } },
        sentinelClientOptions: { socket: { connectTimeout: 2000 } },
        scanInterval: 5000,
      })
    : createClient({
        password: redis.password,
        socket: { host: redis.host, port: redis.port, connectTimeout: 2000 },
      });
  client.on("error", (error) => log("warn", "redis client error", { error: error.message }));
  return client;
};
