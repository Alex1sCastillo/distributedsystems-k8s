import { randomUUID } from "node:crypto";

export class HttpError extends Error {
  constructor(statusCode, message, trace) {
    super(message);
    this.statusCode = statusCode;
    this.trace = trace;
  }
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Valida el cuerpo de una resena y arma el mensaje reviews.created (version 1 del esquema).
export function buildReviewMessage(sku, body, idempotencyHeader) {
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    throw new HttpError(400, "Request body must be a JSON object");
  }
  const reviewer = typeof body.reviewer === "string" ? body.reviewer.trim() : "";
  const comment = typeof body.comment === "string" ? body.comment.trim() : "";
  if (
    reviewer.length < 1 ||
    reviewer.length > 80 ||
    !Number.isInteger(body.rating) ||
    body.rating < 1 ||
    body.rating > 5 ||
    comment.length < 1 ||
    comment.length > 1000
  ) {
    throw new HttpError(400, "Provide reviewer, rating (1-5), and comment within the allowed lengths");
  }
  let idempotencyKey = idempotencyHeader ? String(idempotencyHeader).trim() : "";
  if (idempotencyKey && !UUID_RE.test(idempotencyKey)) {
    throw new HttpError(400, "Idempotency-Key must be a UUID");
  }
  if (!idempotencyKey) idempotencyKey = randomUUID();
  return {
    schemaVersion: 1,
    idempotencyKey,
    sku,
    reviewer,
    rating: body.rating,
    comment,
    createdAt: new Date().toISOString(),
  };
}

// Guarda la resena una sola vez aunque llegue repetida (clave de idempotencia).
export async function persistReview(collection, message) {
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
  return { inserted: result.upsertedCount === 1 };
}
