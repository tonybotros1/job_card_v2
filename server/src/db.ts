import { MongoClient, type Collection, type Db } from 'mongodb';

import { config } from './config.js';
import type { BranchDoc, CardDoc, EventDoc, SessionDoc, TrashDoc, UserDoc } from './domain.js';

let client: MongoClient | undefined;
let database: Db | undefined;

/** Opens the connection and makes sure the indexes exist. Safe to call twice. */
export async function connectDb(): Promise<Db> {
  if (database) return database;
  client = new MongoClient(config.mongoUri, { maxPoolSize: 20, serverSelectionTimeoutMS: 10_000 });
  await client.connect();
  database = client.db(config.mongoDb);
  await ensureIndexes();
  return database;
}

export async function closeDb(): Promise<void> {
  await client?.close();
  client = undefined;
  database = undefined;
}

function db(): Db {
  if (!database) throw new Error('Database is not connected');
  return database;
}

export const cols = {
  get branches(): Collection<BranchDoc> {
    return db().collection<BranchDoc>('branches');
  },
  get users(): Collection<UserDoc> {
    return db().collection<UserDoc>('users');
  },
  get sessions(): Collection<SessionDoc> {
    return db().collection<SessionDoc>('sessions');
  },
  get cards(): Collection<CardDoc> {
    return db().collection<CardDoc>('cards');
  },
  get events(): Collection<EventDoc> {
    return db().collection<EventDoc>('card_events');
  },
  get trash(): Collection<TrashDoc> {
    return db().collection<TrashDoc>('trash');
  },
  /** Small records the server keeps for itself, each under a fixed name. */
  get meta(): Collection<{ _id: string }> {
    return db().collection<{ _id: string }>('meta');
  },
};

async function ensureIndexes(): Promise<void> {
  await Promise.all([
    cols.users.createIndex({ username: 1 }, { unique: true }),
    cols.sessions.createIndex({ tokenHash: 1 }),
    cols.sessions.createIndex({ prevTokenHash: 1 }, { sparse: true }),
    cols.sessions.createIndex({ userId: 1 }),
    cols.sessions.createIndex({ expiresAt: 1 }, { expireAfterSeconds: 0 }),
    cols.sessions.createIndex({ pushToken: 1 }, { sparse: true }),
    // The two lists: open or finished, newest first (the id settles equal times),
    // for one branch and for an admin looking at every branch.
    cols.cards.createIndex({ branchId: 1, open: 1, createdAt: -1, _id: -1 }),
    cols.cards.createIndex({ open: 1, createdAt: -1, _id: -1 }),
    // The dashboard: latest cards and "received today / this week".
    cols.cards.createIndex({ branchId: 1, createdAt: -1 }),
    cols.cards.createIndex({ createdAt: -1 }),
    cols.cards.createIndex({ legacyId: 1 }, { unique: true, sparse: true }),
    cols.cards.createIndex({ clientId: 1 }, { unique: true, sparse: true }),
    cols.cards.createIndex({ plateKey: 1, createdAt: -1 }),
    cols.cards.createIndex({ vinKey: 1, createdAt: -1 }),
    cols.events.createIndex({ cardId: 1, at: 1 }),
    cols.trash.createIndex({ branchId: 1, deletedAt: -1 }),
  ]);
}
