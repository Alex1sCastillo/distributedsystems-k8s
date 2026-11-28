// Dobles de prueba en memoria para Redis, MariaDB, MongoDB y RabbitMQ.
export class FakeRedis {
  constructor() {
    this.data = new Map();
    this.down = false;
  }
  #check() {
    if (this.down) return new Promise(() => {}); // simula Redis colgado (pausado)
    return null;
  }
  async get(key) {
    return this.#check() ?? (this.data.has(key) ? this.data.get(key) : null);
  }
  async set(key, value, options = {}) {
    const hang = this.#check();
    if (hang) return hang;
    if (options.NX && this.data.has(key)) return null;
    this.data.set(key, value);
    return "OK";
  }
  async del(keys) {
    const hang = this.#check();
    if (hang) return hang;
    let n = 0;
    for (const key of [].concat(keys)) if (this.data.delete(key)) n += 1;
    return n;
  }
  async ping() {
    return this.#check() ?? "PONG";
  }
  async *scanIterator({ MATCH }) {
    const prefix = MATCH.replace("*", "");
    yield [...this.data.keys()].filter((key) => key.startsWith(prefix));
  }
}

export const products = [
  { id: 1, sku: "ST-001", name: "Cotton Tote Bag", description: "Bag", price: "3.49" },
  { id: 2, sku: "ST-002", name: "Pencils", description: "Six", price: "4.25" },
];

export class FakePool {
  constructor() {
    this.queries = 0;
    this.down = false;
  }
  async query() {
    if (this.down) throw new Error("connect ECONNREFUSED");
    return [[{ 1: 1 }]];
  }
  async execute(sql, params = []) {
    if (this.down) throw new Error("connect ECONNREFUSED");
    this.queries += 1;
    if (sql.startsWith("SELECT id, sku")) return [products];
    if (sql.startsWith("SELECT 1 FROM products")) return [products.filter((p) => p.sku === params[0]).map(() => ({ 1: 1 }))];
    if (sql.startsWith("UPDATE products")) return [{ affectedRows: products.some((p) => p.sku === params[1]) ? 1 : 0 }];
    throw new Error(`unexpected sql ${sql}`);
  }
}

export class FakeCollection {
  constructor() {
    this.docs = [];
  }
  async updateOne(filter, update) {
    const exists = this.docs.find((doc) => doc.idempotencyKey === filter.idempotencyKey);
    if (exists) return { upsertedCount: 0 };
    this.docs.push({ ...update.$setOnInsert });
    return { upsertedCount: 1 };
  }
  async findOne(filter) {
    return this.docs.find((doc) => doc.idempotencyKey === filter.idempotencyKey) ?? null;
  }
  find(filter) {
    const rows = this.docs.filter((doc) => doc.sku === filter.sku);
    const chain = { sort: () => chain, limit: () => chain, project: () => chain, toArray: async () => rows };
    return chain;
  }
}

export class FakePublisher {
  constructor({ connected = true } = {}) {
    this.connected = connected;
    this.messages = [];
  }
  async publish(routingKey, payload, options) {
    if (!this.connected) return false;
    this.messages.push({ routingKey, payload, options });
    return true;
  }
}
