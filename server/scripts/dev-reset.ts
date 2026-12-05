// Development only: empties the dev database so it can be filled again.
// Refuses to touch anything but a database whose name starts with "jobcard_".
import { MongoClient } from 'mongodb';

import { config } from '../src/config.js';

if (config.isProduction || !config.mongoDb.startsWith('jobcard_')) {
  console.error('dev-reset only works on a development database (jobcard_…)');
  process.exit(1);
}
const client = new MongoClient(config.mongoUri);
await client.connect();
await client.db(config.mongoDb).dropDatabase();
await client.close();
console.log(`Emptied ${config.mongoDb}`);
