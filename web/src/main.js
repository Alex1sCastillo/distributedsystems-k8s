import { startTracing } from "./otel.js";

startTracing();

const rows = document.getElementById("trace-rows");

const record = (label, response, startedAt) => {
  const row = document.createElement("tr");
  const cells = [
    label,
    response ? String(response.status) : "error",
    String(Math.round(performance.now() - startedAt)),
    response?.headers.get("x-web-node") ?? "-",
    response?.headers.get("x-app-node") ?? "-",
  ];
  for (const text of cells) {
    const cell = document.createElement("td");
    cell.textContent = text;
    row.appendChild(cell);
  }
  const idCell = document.createElement("td");
  const code = document.createElement("code");
  code.className = "trace-id";
  code.textContent = response?.headers.get("x-trace-id") ?? "-";
  idCell.appendChild(code);
  row.appendChild(idCell);
  rows.prepend(row);
  while (rows.children.length > 15) rows.lastChild.remove();
  const webNode = response?.headers.get("x-web-node");
  if (webNode) document.getElementById("web-node").textContent = webNode;
};

const api = async (label, path, options = {}) => {
  const startedAt = performance.now();
  try {
    const response = await fetch(`/api${path}`, options);
    record(label, response, startedAt);
    return response;
  } catch (error) {
    record(label, null, startedAt);
    throw error;
  }
};

const loadProducts = async () => {
  const status = document.getElementById("status");
  try {
    const response = await api("GET /products/cheapest", "/products/cheapest");
    if (!response.ok) throw new Error("La API del catalogo no esta disponible.");
    const products = await response.json();
    status.textContent = "";
    const list = document.getElementById("products");
    list.replaceChildren();
    for (const product of products) {
      const item = document.createElement("li");
      item.textContent = `${product.name}: $${Number(product.price).toFixed(2)}`;
      list.appendChild(item);
    }
  } catch (error) {
    status.textContent = error.message;
  }
};

const loadReviews = async () => {
  const status = document.getElementById("reviews-status");
  try {
    const response = await api("GET /products/ST-001/reviews", "/products/ST-001/reviews");
    if (!response.ok) throw new Error("La API de resenas no esta disponible.");
    const { reviews } = await response.json();
    status.textContent = reviews.length === 0 ? "Todavia no hay resenas." : "";
    const list = document.getElementById("reviews");
    list.replaceChildren();
    for (const review of reviews) {
      const item = document.createElement("li");
      item.textContent = `${review.reviewer}: ${review.rating}/5. ${review.comment}`;
      list.appendChild(item);
    }
  } catch (error) {
    status.textContent = error.message;
  }
};

const queryEndpoint = async (path, method = "GET") => {
  const status = document.getElementById("api-result-status");
  const result = document.getElementById("api-result");
  status.textContent = "Consultando...";
  result.textContent = "";
  try {
    const response = await api(`${method} ${path}`, path, { method });
    result.textContent = JSON.stringify(await response.json(), null, 2);
    status.textContent = `${method} ${path}: HTTP ${response.status}`;
  } catch (error) {
    status.textContent = error.message;
  }
};

document.getElementById("query-api").addEventListener("click", () => {
  void queryEndpoint(document.getElementById("api-endpoint").value);
});
document.getElementById("clear-cache").addEventListener("click", () => {
  void queryEndpoint("/cache/clear", "POST");
});

document.getElementById("review-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = new FormData(event.target);
  const status = document.getElementById("review-status");
  const response = await api("POST /products/ST-001/reviews", "/products/ST-001/reviews", {
    method: "POST",
    headers: { "content-type": "application/json", "idempotency-key": crypto.randomUUID() },
    body: JSON.stringify({ reviewer: form.get("reviewer"), rating: Number(form.get("rating")), comment: form.get("comment") }),
  });
  const body = await response.json();
  status.textContent =
    response.status === 202
      ? `En cola (clave ${body.idempotencyKey}). El worker la guardara en unos segundos.`
      : `HTTP ${response.status}: ${body.status ?? body.error}`;
  setTimeout(() => void loadReviews(), 2000);
});

void Promise.all([loadProducts(), loadReviews()]);
