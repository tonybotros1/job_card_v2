import { readFile, stat } from 'node:fs/promises';

import type { ObjectId } from 'mongodb';

import { cols } from '../db.js';
import type { OldDatabase } from './firestore.js';
import { importLegacyCards, removeLegacyCards, type ImportStats } from './import.js';
import type { LegacyCard } from './map.js';
import { copyLegacyPhotos, copyLegacySignatures } from './photos.js';

/**
 * Keeps the cards of the old app flowing into this system until the switch.
 *
 * - A quick pass (every few minutes) reads only what can have changed: cards
 *   created or edited since the last pass, and the cards that are open. It costs
 *   the old project a handful of reads.
 * - A full pass (once a night) compares every card, which also finds cards
 *   deleted over there.
 *
 * Photos of new and changed cards are copied right after. A card somebody has
 * changed in the new system is never overwritten.
 */
const STATE_ID = 'legacySync';
/** Queries reach back this far before the newest change seen, in case of clock differences. */
const OVERLAP_MS = 10 * 60_000;
/** Photos of cards this recent are tried again on every pass until they are all here. */
const RETRY_PHOTOS_DAYS = 3;
/** A full pass never removes more cards than this at once. */
const MAX_REMOVALS = 25;

export interface SyncState {
  _id: string;
  /** Newest creation or edit time seen in the old system (ISO). */
  newest?: string;
  lastQuickAt?: Date;
  lastFullAt?: Date;
  lastError?: string;
  lastErrorAt?: Date;
}

export interface SyncResult {
  mode: 'quick' | 'full';
  stats: ImportStats;
  photos: { copied: number; failed: number; missing: number };
  reads: number;
}

export async function syncState(): Promise<SyncState | null> {
  return cols.meta.findOne({ _id: STATE_ID }) as Promise<SyncState | null>;
}

/**
 * Which photo files still exist at the old address. The list was made when the
 * data was first moved; a photo taken after that day is taken to exist.
 */
export async function photoExistsFrom(listFile: string | undefined): Promise<((stem: string) => boolean) | undefined> {
  if (!listFile) return undefined;
  try {
    const stems = new Set((await readFile(listFile, 'utf8')).split('\n').filter(Boolean));
    const listedAt = (await stat(listFile)).mtimeMs - 2 * 86_400_000;
    return (stem) => stems.has(stem) || Number(stem) > listedAt;
  } catch {
    return undefined;
  }
}

const timeOf = (value: string | undefined) => {
  const ms = value ? Date.parse(value) : NaN;
  return Number.isNaN(ms) ? 0 : ms;
};
const newestOf = (cards: LegacyCard[], floor: number) =>
  cards.reduce((newest, card) => Math.max(newest, timeOf(card.timestamp), timeOf(card.editing_time)), floor);

export async function syncOnce(
  old: OldDatabase,
  options: { mode: 'quick' | 'full'; photoExists?: (stem: string) => boolean; dryRun?: boolean },
): Promise<SyncResult> {
  const dryRun = options.dryRun ?? false;
  const state = await syncState();
  // Nothing to start from yet: the first pass has to be a full one.
  const mode = options.mode === 'quick' && !state?.newest ? 'full' : options.mode;
  const readsBefore = old.reads;
  const branches = await old.branches();
  const previous = timeOf(state?.newest);

  let stats: ImportStats;
  let touched: ObjectId[];
  let newest = previous;

  if (mode === 'full') {
    const all = await old.allCards();
    ({ stats, touched } = await importLegacyCards(all, { branches, photoExists: options.photoExists, full: true, maxRemovals: MAX_REMOVALS, dryRun }));
    newest = newestOf(all, previous);
  } else {
    const since = { timestampValue: new Date(previous - OVERLAP_MS).toISOString() };
    const [created, edited, open] = await Promise.all([
      old.cardsWhere('timestamp', 'GREATER_THAN', since),
      old.cardsWhere('editing_time', 'GREATER_THAN', since),
      old.cardsWhere('status', 'EQUAL', { booleanValue: true }),
    ]);
    const changed = new Map<string, LegacyCard>();
    for (const card of [...created, ...edited, ...open]) changed.set(card.id, card);

    // A card that is open here but no longer open there was finished or deleted:
    // marking a card finished leaves no date behind, so it is looked up by itself.
    const deleted: string[] = [];
    const openHere = await cols.cards
      .find({ legacyId: { $exists: true }, open: true, updatedBy: { $exists: false } }, { projection: { legacyId: 1 } })
      .toArray();
    for (const card of openHere) {
      if (changed.has(card.legacyId!)) continue;
      const there = await old.card(card.legacyId!);
      if (there) changed.set(there.id, there);
      else deleted.push(card.legacyId!);
    }

    ({ stats, touched } = await importLegacyCards(changed.values(), { branches, photoExists: options.photoExists, full: false, dryRun }));
    stats.removed = await removeLegacyCards(deleted, dryRun);
    newest = newestOf([...created, ...edited], previous);
  }

  // Photos and signatures: of what just changed, and of recent cards whose copy failed earlier.
  const photos = { copied: 0, failed: 0, missing: 0 };
  if (!dryRun) {
    const recent = new Date(Date.now() - RETRY_PHOTOS_DAYS * 86_400_000);
    const which = { legacyId: { $exists: true }, $or: [{ _id: { $in: touched } }, { createdAt: { $gte: recent } }] };
    await copyLegacySignatures(which);
    const copy = await copyLegacyPhotos(which);
    Object.assign(photos, { copied: copy.copied, failed: copy.failed, missing: copy.missing });
    const now = new Date();
    await cols.meta.updateOne(
      { _id: STATE_ID },
      {
        $set: { newest: new Date(newest).toISOString(), ...(mode === 'full' ? { lastFullAt: now } : {}), lastQuickAt: now },
        $unset: { lastError: '', lastErrorAt: '' },
      },
      { upsert: true },
    );
  }
  return { mode, stats, photos, reads: old.reads - readsBefore };
}

export async function recordSyncError(error: unknown): Promise<void> {
  await cols.meta.updateOne(
    { _id: STATE_ID },
    { $set: { lastError: String((error as Error).message ?? error).slice(0, 300), lastErrorAt: new Date() } },
    { upsert: true },
  );
}
