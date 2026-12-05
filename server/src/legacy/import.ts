import { ObjectId, type AnyBulkWriteOperation } from 'mongodb';

import { cols } from '../db.js';
import type { CardDoc } from '../domain.js';
import { removePhotoFiles } from '../files/storage.js';
import { cardFromLegacy, type LegacyCard } from './map.js';

/**
 * Brings cards of the old system into the database. Safe to repeat: cards are
 * matched by their old id, photos already copied here are kept, and a card
 * somebody has changed in the new system is never overwritten or removed.
 */
export interface ImportOptions {
  /** Old branch accounts; new ones are added, known ones found by their old user id. */
  branches: { name: string; legacyUserId: string }[];
  /** Whether a photo file still exists at its old address (dead links are dropped). */
  photoExists?: (stem: string) => boolean;
  /**
   * The cards given are ALL the old system has: cards of ours it no longer has
   * were deleted there and are removed here too.
   */
  full: boolean;
  /** A full run that would remove more cards than this removes none (a broken listing must not empty the database). */
  maxRemovals?: number;
  /** Count only; change nothing. */
  dryRun?: boolean;
}

export interface ImportStats {
  read: number;
  added: number;
  refreshed: number;
  unchanged: number;
  keptAsEdited: number;
  noBranch: number;
  removed: number;
  /** A full run found more missing cards than allowed and removed none. */
  removalsHeldBack: number;
}

/** Everything the old system decides about a card, as one comparable string. */
function fingerprint(card: Omit<CardDoc, '_id'>): string {
  return JSON.stringify([
    card.branchId.toHexString(),
    card.customerName,
    card.phone,
    card.email,
    card.brand,
    card.model,
    card.trim,
    card.year,
    card.plate,
    card.mileage,
    card.chassis,
    card.color,
    card.receivedOn,
    card.comments,
    card.fuel,
    card.stage,
    card.createdAt.getTime(),
    card.updatedAt.getTime(),
    card.photos.map((photo) => photo.id),
    card.signature?.legacyUrl ?? '',
  ]);
}

async function branchIds(branches: ImportOptions['branches'], dryRun: boolean): Promise<Map<string, ObjectId>> {
  const byUser = new Map<string, ObjectId>();
  for (const branch of branches) {
    if (!branch.legacyUserId) continue;
    const existing = await cols.branches.findOne({ legacyUserId: branch.legacyUserId });
    const id = existing?._id ?? new ObjectId();
    if (!existing && !dryRun) {
      await cols.branches.insertOne({ _id: id, name: branch.name, legacyUserId: branch.legacyUserId, createdAt: new Date() });
    }
    byUser.set(branch.legacyUserId, id);
  }
  return byUser;
}

async function removeCard(card: CardDoc): Promise<void> {
  for (const photo of card.photos) await removePhotoFiles(photo);
  await cols.cards.deleteOne({ _id: card._id });
}

export async function importLegacyCards(
  cards: Iterable<LegacyCard> | AsyncIterable<LegacyCard>,
  options: ImportOptions,
): Promise<{ stats: ImportStats; touched: ObjectId[] }> {
  const dryRun = options.dryRun ?? false;
  const branchByUser = await branchIds(options.branches, dryRun);
  const stats: ImportStats = { read: 0, added: 0, refreshed: 0, unchanged: 0, keptAsEdited: 0, noBranch: 0, removed: 0, removalsHeldBack: 0 };
  const touched: ObjectId[] = [];
  const seen = new Set<string>();

  // What is here already. A full run compares everything; otherwise only the cards given.
  const incoming: LegacyCard[] = [];
  for await (const card of cards) incoming.push(card);
  const current = new Map<string, CardDoc>();
  const known = options.full ? { legacyId: { $exists: true } } : { legacyId: { $in: incoming.map((card) => card.id) } };
  for await (const card of cols.cards.find(known)) current.set(card.legacyId!, card);

  let batch: AnyBulkWriteOperation<CardDoc>[] = [];
  const flush = async () => {
    if (batch.length > 0 && !dryRun) await cols.cards.bulkWrite(batch, { ordered: false });
    batch = [];
  };

  for (const legacy of incoming) {
    stats.read += 1;
    const branchId = branchByUser.get(legacy.user_id ?? '');
    if (!branchId) {
      // A card that belongs to no branch was not visible in the old app either.
      stats.noBranch += 1;
      continue;
    }
    seen.add(legacy.id);
    const existing = current.get(legacy.id);
    if (existing?.updatedBy) {
      stats.keptAsEdited += 1;
      continue;
    }
    const card = cardFromLegacy(legacy, branchId, existing?.photos, options.photoExists);
    if (!existing) {
      const _id = new ObjectId();
      batch.push({ insertOne: { document: { _id, ...card } } });
      touched.push(_id);
      stats.added += 1;
    } else if (fingerprint(card) === fingerprint(existing)) {
      // Nothing changed in the old system: leave the card alone. This also keeps
      // the import out of the way of a photo copy that is running.
      stats.unchanged += 1;
    } else {
      // Photos removed in the old app since the last run: their copies go too.
      const kept = new Set(card.photos.map((photo) => photo.id));
      if (!dryRun) for (const photo of existing.photos) if (!kept.has(photo.id)) await removePhotoFiles(photo);
      // A signature already copied here stays as it is.
      const signature = existing.signature?.path ? existing.signature : card.signature;
      batch.push({
        replaceOne: { filter: { _id: existing._id }, replacement: { ...card, ...(signature ? { signature } : {}) } },
      });
      touched.push(existing._id);
      stats.refreshed += 1;
    }
    if (batch.length >= 500) await flush();
  }
  await flush();

  if (options.full) {
    // Cards deleted in the old app since the last run, unless someone already works on them here.
    const gone = [...current].filter(([legacyId, card]) => !seen.has(legacyId) && !card.updatedBy).map(([, card]) => card);
    if (gone.length > (options.maxRemovals ?? Infinity)) {
      stats.removalsHeldBack = gone.length;
    } else {
      if (!dryRun) for (const card of gone) await removeCard(card);
      stats.removed = gone.length;
    }
  }
  return { stats, touched };
}

/** Removes cards the old app deleted, by their old ids. Cards edited here stay. */
export async function removeLegacyCards(legacyIds: string[], dryRun = false): Promise<number> {
  let removed = 0;
  for await (const card of cols.cards.find({ legacyId: { $in: legacyIds } })) {
    if (card.updatedBy) continue;
    if (!dryRun) await removeCard(card);
    removed += 1;
  }
  return removed;
}
