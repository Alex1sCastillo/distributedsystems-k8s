// Pruebas de desempeno con k6. El escenario se elige con la variable SCENARIO:
//   smoke | load | stress | spike | soak | cache
// Se ejecuta dentro del cluster (perf/run-k6.sh) a traves de Traefik, igual que un usuario real.
import http from "k6/http";
import { check, sleep } from "k6";

const TARGET = __ENV.TARGET || "http://traefik.kube-system.svc.cluster.local";
const HOST = __ENV.HOST_HEADER || "tienda.lab";
const SCENARIO = __ENV.SCENARIO || "smoke";
const params = { headers: { Host: HOST }, tags: { name: "cheapest" } };

const scenarios = {
  smoke: { executor: "constant-vus", vus: 2, duration: "30s" },
  load: { executor: "constant-vus", vus: 50, duration: __ENV.DURATION || "10m" },
  stress: {
    executor: "ramping-vus",
    startVUs: 10,
    stages: [
      { duration: "1m", target: 25 },
      { duration: "1m", target: 50 },
      { duration: "1m", target: 100 },
      { duration: "1m", target: 200 },
      { duration: "1m", target: 400 },
      { duration: "30s", target: 0 },
    ],
  },
  spike: {
    executor: "ramping-vus",
    startVUs: 5,
    stages: [
      { duration: "30s", target: 5 },
      { duration: "5s", target: 300 },
      { duration: "20s", target: 300 },
      { duration: "5s", target: 5 },
      { duration: "30s", target: 5 },
    ],
  },
  soak: { executor: "constant-vus", vus: 30, duration: __ENV.DURATION || "20m" },
  cache: { executor: "constant-vus", vus: 1, duration: "1m" },
};

export const options = {
  scenarios: { main: scenarios[SCENARIO] },
  summaryTrendStats: ["avg", "min", "med", "p(90)", "p(95)", "p(99)", "max"],
  thresholds: {
    http_req_failed: ["rate<0.01"],
    http_req_duration: ["p(95)<200"],
  },
};

export default function () {
  if (SCENARIO === "cache") {
    // Mitad de las veces limpia la cache antes de leer: compara "miss" contra "hit".
    if (__ITER % 2 === 0) http.post(`${TARGET}/api/cache/clear`, null, { headers: { Host: HOST }, tags: { name: "clear" } });
    const res = http.get(`${TARGET}/api/products/cheapest`, { headers: { Host: HOST }, tags: { name: __ITER % 2 === 0 ? "miss" : "hit" } });
    check(res, { "200": (r) => r.status === 200 });
    sleep(0.5);
    return;
  }
  const res = http.get(`${TARGET}/api/products/cheapest`, params);
  check(res, { "status 200": (r) => r.status === 200 });
}
