// Inicializa el esquema del catalogo (MariaDB) y los indices/datos de ejemplo de resenas (MongoDB).
// Es idempotente: se puede ejecutar muchas veces. En Kubernetes corre como Job (catalog-init).
import { readFile } from "node:fs/promises";
import mysql from "mysql2/promise";
import { loadConfig } from "./src/config.js";
import { createMongo } from "./src/clients.js";
import { sleep } from "./src/util.js";

// El init no necesita Redis ni RabbitMQ: se rellenan valores para que loadConfig no falle.
const config = loadConfig({ REDIS_HOST: "unused", ...process.env, AMQP_HOST: "" });

const connectToMariaDb = async () => {
  for (let attempt = 1; attempt <= 60; attempt += 1) {
    try {
      return await mysql.createConnection({
        host: config.db.host,
        port: config.db.port,
        database: config.db.database,
        user: config.db.user,
        password: config.db.password,
        multipleStatements: true,
      });
    } catch (error) {
      if (attempt === 60) throw error;
      console.log(`MariaDB is not ready (${error.code || error.message}); retrying (${attempt}/60)`);
      await sleep(5000);
    }
  }
  throw new Error("MariaDB connection retry limit reached");
};

const connection = await connectToMariaDb();
try {
  const schema = await readFile(new URL("./database/catalog.sql", import.meta.url), "utf8");
  await connection.query(schema);
  console.log("Product catalog schema initialized");
} finally {
  await connection.end();
}

const mongo = createMongo(config.mongo);
try {
  for (let attempt = 1; attempt <= 60; attempt += 1) {
    try {
      await mongo.connect();
      break;
    } catch (error) {
      if (attempt === 60) throw error;
      console.log(`MongoDB is not ready (${error.message}); retrying (${attempt}/60)`);
      await sleep(5000);
    }
  }
  const reviews = mongo.db(config.mongo.database).collection("product_reviews");
  await reviews.createIndex({ sku: 1, createdAt: -1 });
  await reviews.createIndex(
    { idempotencyKey: 1 },
    { unique: true, partialFilterExpression: { idempotencyKey: { $type: "string" } } },
  );
  const samples = [
    ["sample-st-001", "ST-001", "Alex", 5, "Sturdy and convenient for grocery shopping.", "2025-01-15T12:00:00.000Z"],
    ["sample-st-003", "ST-003", "Sam", 4, "A comfortable everyday mug.", "2025-01-16T12:00:00.000Z"],
  ];
  for (const [sampleId, sku, reviewer, rating, comment, createdAt] of samples) {
    await reviews.updateOne(
      { sampleId },
      { $setOnInsert: { sampleId, sku, reviewer, rating, comment, createdAt: new Date(createdAt) } },
      { upsert: true },
    );
  }
  await reviews.createIndex({ sampleId: 1 }, { unique: true, sparse: true });
  console.log("Product reviews initialized in MongoDB");
} finally {
  await mongo.close();
}
