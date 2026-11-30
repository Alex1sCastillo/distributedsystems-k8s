import { createServer } from "node:http";
import { trace as otelTrace } from "@opentelemetry/api";
import { readCheapest } from "./cache.js";
import { HttpError, buildReviewMessage, persistReview } from "./reviews.js";
import { log, withTimeout } from "./util.js";

const CHEAPEST_SQL =
  "SELECT id, sku, name, description, price FROM products ORDER BY price ASC, id ASC LIMIT 10";

const readJsonBody = async (request) => {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 16_384) throw new HttpError(413, "Request body is too large");
    chunks.push(chunk);
  }
  try {
    return JSON.parse(Buffer.concat(chunks).toString("utf8"));
  } catch {
    throw new HttpError(400, "Request body must be valid JSON");
  }
};

export function createApp(deps) {
  const { config, pool, mongoDb, reviews, cache, publisher, state } = deps;

  const sendJson = (response, statusCode, payload, trace, extraHeaders = {}) => {
    const headers = { "content-type": "application/json; charset=utf-8", "x-app-node": config.nodeName, ...extraHeaders };
    const traceId = otelTrace.getActiveSpan()?.spanContext().traceId;
    if (traceId && traceId !== "00000000000000000000000000000000") headers["x-trace-id"] = traceId;
    if (config.legacyTraceHeader && trace) headers["x-request-trace"] = trace.join(" -> ");
    response.writeHead(statusCode, headers);
    response.end(JSON.stringify(payload));
  };

  const loadCheapestFromDb = async () => {
    const [rows] = await pool.execute(CHEAPEST_SQL);
    return rows;
  };

  const check = async (name, fn) => {
    try {
      await withTimeout(fn(), 1000, name);
      return "ok";
    } catch (error) {
      return `error: ${error.message}`;
    }
  };

  const handler = async (request, response) => {
    const url = new URL(request.url, "http://localhost");
    const path = url.pathname;
    const trace = [
      request.headers["x-presentation-lb"] || "ingress",
      request.headers["x-web-node"] || "web",
      request.headers["x-application-lb"] || "service",
      config.nodeName,
    ];

    // Vivo: el proceso responde. Kubernetes lo reinicia si esto falla (livenessProbe).
    if (request.method === "GET" && path === "/healthz") {
      sendJson(response, 200, { status: "alive" });
      return;
    }

    // Listo: ya conecto y MariaDB responde. Si falla, el Service deja de mandarle trafico (readinessProbe).
    if (request.method === "GET" && path === "/readyz") {
      if (!state.started || state.shuttingDown) {
        sendJson(response, 503, { status: "starting" });
        return;
      }
      const db = await check("mariadb", () => pool.query("SELECT 1"));
      sendJson(response, db === "ok" ? 200 : 503, { status: db === "ok" ? "ready" : "not-ready", mariadb: db });
      return;
    }

    // Salud completa (compatibilidad con Compose y Nagios): revisa todas las dependencias.
    if (request.method === "GET" && path === "/health") {
      const [mariadb, mongodb, redis] = await Promise.all([
        check("mariadb", () => pool.query("SELECT 1")),
        check("mongodb", () => mongoDb.command({ ping: 1 })),
        check("redis", () => cache.client.ping()),
      ]);
      const rabbitmq = publisher ? (publisher.connected ? "ok" : "error: not connected") : "disabled";
      const ok = [mariadb, mongodb, redis].every((value) => value === "ok");
      sendJson(
        response,
        ok ? 200 : 503,
        { status: ok ? "ok" : "degraded", mariadb, mongodb, redis, rabbitmq },
        [...trace, "mariadb", "mongodb", "redis"],
      );
      return;
    }

    if (request.method === "GET" && path === "/") {
      sendJson(
        response,
        200,
        {
          service: "store-catalog-api",
          version: "2.1.0",
          node: config.nodeName,
          products: "/products/cheapest",
          reviews: "/products/{sku}/reviews",
          asyncReviews: Boolean(publisher),
        },
        trace,
      );
      return;
    }

    if (request.method === "GET" && path === "/products/cheapest") {
      const products = await readCheapest({
        cache,
        loadFromDb: loadCheapestFromDb,
        requestRefresh: publisher ? () => publisher.publish("catalog.refresh", { reason: "cache-miss" }) : null,
        trace,
      });
      const cacheStatus = trace.some((step) => step.includes("hit") || step.includes("llenada")) ? "hit" : "miss";
      sendJson(response, 200, products, trace, { "x-cache": cacheStatus });
      return;
    }

    if (request.method === "POST" && path === "/cache/clear") {
      const removed = await cache.invalidateCatalog();
      sendJson(response, 200, { cachePrefix: "store:products:", keysRemoved: removed }, [
        ...trace,
        "redis (delete catalog keys)",
      ]);
      return;
    }

    // Cambio de catalogo (protegido en el Ingress con autenticacion basica).
    const priceMatch = path.match(/^\/admin\/products\/([A-Za-z0-9-]+)\/price$/);
    if (priceMatch && request.method === "PUT") {
      const body = await readJsonBody(request);
      const price = Number(body?.price);
      if (!Number.isFinite(price) || price < 0 || price > 100000) {
        throw new HttpError(400, "price must be a number between 0 and 100000");
      }
      const [result] = await pool.execute("UPDATE products SET price = ? WHERE sku = ?", [price, priceMatch[1]]);
      if (result.affectedRows === 0) throw new HttpError(404, "Product not found", trace);
      trace.push("mariadb (update)");
      const published = publisher ? await publisher.publish("catalog.changed", { sku: priceMatch[1], price }) : false;
      if (published) {
        trace.push("rabbitmq (catalog.changed)");
      } else {
        await cache.invalidateCatalog();
        trace.push("redis (invalidacion directa)");
      }
      sendJson(response, 200, { sku: priceMatch[1], price, invalidation: published ? "queued" : "direct" }, trace);
      return;
    }

    const statusMatch = path.match(/^\/reviews\/status\/([0-9a-fA-F-]{36})$/);
    if (statusMatch && request.method === "GET") {
      const found = await reviews.findOne({ idempotencyKey: statusMatch[1] }, { projection: { _id: 0 } });
      sendJson(response, found ? 200 : 404, found ? { persisted: true, review: found } : { persisted: false }, [
        ...trace,
        "mongodb",
      ]);
      return;
    }

    const reviewMatch = path.match(/^\/products\/([A-Za-z0-9-]+)\/reviews$/);
    if (reviewMatch && request.method === "GET") {
      const productReviews = await reviews
        .find({ sku: reviewMatch[1] })
        .sort({ createdAt: -1 })
        .limit(50)
        .project({ _id: 0, reviewer: 1, rating: 1, comment: 1, createdAt: 1 })
        .toArray();
      sendJson(response, 200, { sku: reviewMatch[1], reviews: productReviews }, [...trace, "mongodb"]);
      return;
    }

    if (reviewMatch && request.method === "POST") {
      if (!request.headers["content-type"]?.includes("application/json")) {
        throw new HttpError(415, "Content-Type must be application/json");
      }
      const body = await readJsonBody(request);
      const message = buildReviewMessage(reviewMatch[1], body, request.headers["idempotency-key"]);
      trace.push("mariadb (product lookup)");
      const [matches] = await pool.execute("SELECT 1 FROM products WHERE sku = ? LIMIT 1", [reviewMatch[1]]);
      if (matches.length === 0) throw new HttpError(404, "Product not found", trace);

      if (publisher) {
        const published = await publisher.publish("reviews.created", message, {
          messageId: message.idempotencyKey,
          headers: { "x-schema": "reviews.created.v1", "x-attempt": 1 },
        });
        if (published) {
          sendJson(
            response,
            202,
            { status: "queued", idempotencyKey: message.idempotencyKey, statusUrl: `/api/reviews/status/${message.idempotencyKey}` },
            [...trace, "rabbitmq (reviews.created)"],
          );
          return;
        }
        trace.push("rabbitmq (no disponible, escritura directa)");
      }
      await persistReview(reviews, message);
      sendJson(response, 201, { status: "stored", ...message }, [...trace, "mongodb (insert review)"]);
      return;
    }

    sendJson(response, 404, { error: "Not found" }, trace);
  };

  return createServer((request, response) => {
    handler(request, response).catch((error) => {
      if (!(error instanceof HttpError)) log("error", "request failed", { path: request.url, error: error.message });
      if (response.headersSent) {
        response.destroy();
        return;
      }
      const status = error instanceof HttpError ? error.statusCode : 503;
      const message = error instanceof HttpError ? error.message : "Service temporarily unavailable";
      sendJson(response, status, { error: message }, error.trace);
    });
  });
}
