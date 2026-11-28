// Logica del worker separada del transporte para poder probarla sin RabbitMQ.
import Ajv from "ajv/dist/2020.js";
import addFormats from "ajv-formats";
import reviewSchema from "../schemas/reviews.created.v1.json" with { type: "json" };

const ajv = new Ajv({ allErrors: true });
addFormats(ajv);
const validateReview = ajv.compile(reviewSchema);

export const MAX_ATTEMPTS = 5;
export const CACHE_PREFIX = "store:products:";
export const CHEAPEST_KEY = `${CACHE_PREFIX}cheapest:v1`;

// Espera creciente: intentos 1-2 esperan 5 s, intentos 3-4 esperan 30 s, el 5.o va a la DLQ.
export const retryRoutingKey = (attempt) => (attempt <= 2 ? "reviews.created.5s" : "reviews.created.30s");

export async function handleReview({ body, attempt, collection }) {
  let message;
  try {
    message = JSON.parse(body);
  } catch {
    return { action: "dlq", reason: "invalid-json" };
  }
  if (!validateReview(message)) {
    return { action: "dlq", reason: `schema: ${ajv.errorsText(validateReview.errors)}` };
  }
  try {
    const result = await collection.updateOne(
      { idempotencyKey: message.idempotencyKey },
      {
        $setOnInsert: {
          idempotencyKey: message.idempotencyKey,
          sku: message.sku,
          reviewer: message.reviewer,
          rating: message.rating,
          comment: message.comment,
          createdAt: new Date(message.createdAt),
        },
      },
      { upsert: true },
    );
    return { action: "ack", duplicate: result.upsertedCount === 0 };
  } catch (error) {
    if (attempt >= MAX_ATTEMPTS) return { action: "dlq", reason: `max-attempts: ${error.message}` };
    return { action: "retry", routingKey: retryRoutingKey(attempt), nextAttempt: attempt + 1, reason: error.message };
  }
}

// Borra solo las claves del catalogo.
export async function invalidateCatalog(redis) {
  let removed = 0;
  for await (const batch of redis.scanIterator({ MATCH: `${CACHE_PREFIX}*`, COUNT: 100 })) {
    const keys = Array.isArray(batch) ? batch : [batch];
    if (keys.length > 0) removed += await redis.del(keys);
  }
  return removed;
}

export async function refreshCatalog({ pool, redis, ttlSeconds }) {
  const [rows] = await pool.execute(
    "SELECT id, sku, name, description, price FROM products ORDER BY price ASC, id ASC LIMIT 10",
  );
  await redis.set(CHEAPEST_KEY, JSON.stringify(rows), { EX: ttlSeconds });
  return rows.length;
}
