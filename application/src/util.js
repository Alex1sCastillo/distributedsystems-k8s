export class TimeoutError extends Error {}

// Rechaza si la promesa tarda mas de "ms". Evita que una dependencia colgada (Redis en pausa,
// por ejemplo) bloquee la peticion completa: fue uno de los hallazgos de las pruebas en Compose.
export const withTimeout = (promise, ms, label = "operation") => {
  let timer;
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new TimeoutError(`${label} timed out after ${ms} ms`)), ms);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
};

export const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

export const log = (level, message, extra = {}) => {
  // Una linea JSON por evento: el colector de OpenTelemetry la manda a Loki tal cual.
  const line = JSON.stringify({ time: new Date().toISOString(), level, message, ...extra });
  if (level === "error") console.error(line);
  else console.log(line);
};
