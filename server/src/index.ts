import { mkdir } from 'node:fs/promises';

import { config } from './config.js';
import { closeDb, connectDb } from './db.js';
import { buildServer } from './server.js';

await mkdir(config.filesDir, { recursive: true });
await connectDb();
const app = await buildServer();
await app.listen({ port: config.port, host: '0.0.0.0' });
app.log.warn(`Job Card API listening on :${config.port} (${config.env}, database ${config.mongoDb})`);

for (const signal of ['SIGINT', 'SIGTERM'] as const) {
  process.once(signal, async () => {
    await app.close();
    await closeDb();
    process.exit(0);
  });
}
