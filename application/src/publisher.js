// Publicador de mensajes hacia RabbitMQ con reconexion automatica y confirmaciones.
// Si RabbitMQ no esta disponible, publish() devuelve false y la API usa su ruta sincrona.
import amqp from "amqplib";
import { amqpUrl } from "./config.js";
import { log, withTimeout } from "./util.js";

export class Publisher {
  constructor(config, { connect = amqp.connect } = {}) {
    this.config = config;
    this.connect = connect;
    this.channel = null;
    this.connection = null;
    this.closing = false;
    this.retryMs = 1000;
  }

  get connected() {
    return this.channel !== null;
  }

  async start() {
    try {
      this.connection = await this.connect(amqpUrl(this.config), { clientProperties: { connection_name: "store-api" } });
      this.connection.on("error", (error) => log("warn", "amqp connection error", { error: error.message }));
      this.connection.on("close", () => this.#reset());
      const channel = await this.connection.createConfirmChannel();
      // La topologia (exchanges y colas) la crea el Job rabbitmq-bootstrap desde messaging/topology.json.
      // Aqui solo se comprueba que exista, para no declararla con argumentos distintos.
      await channel.checkExchange(this.config.exchange);
      channel.on("close", () => this.#reset());
      this.channel = channel;
      this.retryMs = 1000;
      log("info", "amqp publisher ready", { host: this.config.host });
    } catch (error) {
      log("warn", "amqp not available yet, retrying", { error: error.message, retryMs: this.retryMs });
      this.#reset();
    }
  }

  #reset() {
    this.channel = null;
    if (this.closing) return;
    clearTimeout(this.timer);
    this.timer = setTimeout(() => void this.start(), this.retryMs);
    this.retryMs = Math.min(this.retryMs * 2, 30000);
  }

  // Devuelve true si el broker confirmo el mensaje.
  async publish(routingKey, payload, { messageId, headers = {} } = {}) {
    if (!this.channel) return false;
    const body = Buffer.from(JSON.stringify(payload));
    const confirmed = new Promise((resolve, reject) => {
      this.channel.publish(
        this.config.exchange,
        routingKey,
        body,
        {
          persistent: true,
          contentType: "application/json",
          messageId,
          timestamp: Math.floor(Date.now() / 1000),
          headers,
        },
        (error) => (error ? reject(error) : resolve(true)),
      );
    });
    try {
      return await withTimeout(confirmed, this.config.confirmTimeoutMs, "amqp.publish");
    } catch (error) {
      log("warn", "amqp publish failed", { routingKey, error: error.message });
      return false;
    }
  }

  async close() {
    this.closing = true;
    clearTimeout(this.timer);
    try {
      await this.connection?.close();
    } catch {
      // ya estaba cerrada
    }
  }
}
