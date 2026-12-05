import type { Filter, ObjectId } from 'mongodb';

import { cols } from '../db.js';
import type { CardDoc, PhotoDoc } from '../domain.js';
import { storePhoto } from '../files/images.js';
import { newKey, saveFile } from '../files/storage.js';

/**
 * Copies photos and signatures that are still at their old address onto this
 * server (original, view copy and thumbnail). Safe to repeat: what is already
 * here is skipped.
 */
class NotFound extends Error {}

async function download(url: string): Promise<Buffer> {
  let lastError: unknown;
  for (let attempt = 1; attempt <= 4; attempt += 1) {
    try {
      const response = await fetch(url, { signal: AbortSignal.timeout(180_000) });
      if (response.status === 404) throw new NotFound();
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      return Buffer.from(await response.arrayBuffer());
    } catch (error) {
      if (error instanceof NotFound) throw error;
      lastError = error;
      await new Promise((resolve) => setTimeout(resolve, attempt * 2000));
    }
  }
  throw lastError;
}

async function inParallel<T>(items: T[], concurrency: number, work: (item: T) => Promise<void>): Promise<void> {
  const queue = [...items];
  await Promise.all(
    Array.from({ length: concurrency }, async () => {
      for (;;) {
        const item = queue.shift();
        if (item === undefined) return;
        await work(item);
      }
    }),
  );
}

export interface CopyResult {
  copied: number;
  failed: number;
  /** No longer at the old address. */
  missing: number;
  bytes: number;
}

/** Signatures of the chosen cards (small files). */
export async function copyLegacySignatures(cards: Filter<CardDoc>, concurrency = 8): Promise<CopyResult> {
  const result: CopyResult = { copied: 0, failed: 0, missing: 0, bytes: 0 };
  const waiting = await cols.cards
    .find({ $and: [cards, { 'signature.legacyUrl': { $exists: true }, 'signature.path': { $exists: false } }] }, { projection: { signature: 1, createdAt: 1 } })
    .toArray();
  await inParallel(waiting, concurrency, async (card) => {
    try {
      const data = await download(card.signature!.legacyUrl!);
      const path = `${newKey('s', card.createdAt)}.png`;
      await saveFile(path, data);
      await cols.cards.updateOne({ _id: card._id }, { $set: { 'signature.path': path } });
      result.copied += 1;
      result.bytes += data.length;
    } catch (error) {
      if (error instanceof NotFound) result.missing += 1;
      else result.failed += 1;
    }
  });
  return result;
}

/** Photos of the chosen cards, newest first; `progress` is called now and then. */
export async function copyLegacyPhotos(
  cards: Filter<CardDoc>,
  options: { concurrency?: number; progress?: (done: number, total: number, result: CopyResult) => void } = {},
): Promise<CopyResult & { total: number }> {
  const jobs: { cardId: ObjectId; photo: PhotoDoc }[] = [];
  const found = cols.cards.find({ $and: [cards, { 'photos.state': { $in: ['legacy', 'thumb'] } }] }, { projection: { photos: 1 } });
  for await (const card of found) {
    for (const photo of card.photos) {
      if (photo.state !== 'ready' && photo.legacyUrl) jobs.push({ cardId: card._id, photo });
    }
  }
  // Newest first, so the cards people open most are complete soonest.
  jobs.sort((a, b) => (b.photo.takenAt?.getTime() ?? 0) - (a.photo.takenAt?.getTime() ?? 0));

  const result: CopyResult = { copied: 0, failed: 0, missing: 0, bytes: 0 };
  const total = jobs.length;
  let done = 0;
  await inParallel(jobs, options.concurrency ?? 8, async ({ cardId, photo }) => {
    try {
      const original = await download(photo.legacyUrl!);
      result.bytes += original.length;
      const stored = await storePhoto(original, {
        id: photo.id,
        key: photo.key, // a thumbnail-only photo keeps its place
        takenAt: photo.takenAt,
        legacyUrl: photo.legacyUrl,
      });
      await cols.cards.updateOne({ _id: cardId }, { $set: { 'photos.$[p]': stored } }, { arrayFilters: [{ 'p.id': photo.id }] });
      result.copied += 1;
    } catch (error) {
      if (error instanceof NotFound) result.missing += 1;
      else result.failed += 1;
    }
    done += 1;
    if (done % 200 === 0) options.progress?.(done, total, result);
  });
  return { ...result, total };
}
