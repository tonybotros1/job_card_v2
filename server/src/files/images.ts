import sharp from 'sharp';

import type { PhotoDoc } from '../domain.js';
import { newKey, PHOTO_SUFFIX, saveFile } from './storage.js';

/** Long side of each stored size, in pixels. */
export const SIZES = { thumb: 480, view: 1600, placeholder: 16 } as const;

// One image at a time per core is plenty; libvips threads inside each job.
sharp.cache(false);

export interface ProcessedPhoto {
  thumb: Buffer;
  view: Buffer;
  placeholder: string;
  width: number;
  height: number;
}

async function resized(input: Buffer, longSide: number, quality: number, effort: number): Promise<Buffer> {
  return sharp(input, { failOn: 'none' })
    .rotate() // apply the camera's orientation, then drop the tag
    .resize({ width: longSide, height: longSide, fit: 'inside', withoutEnlargement: true })
    .webp({ quality, effort })
    .toBuffer();
}

/** Thumbnail and tiny blurred preview from any picture (used for old thumbnails too). */
export async function makeThumb(input: Buffer): Promise<{ thumb: Buffer; placeholder: string; width: number; height: number }> {
  const [thumb, tiny, meta] = await Promise.all([
    resized(input, SIZES.thumb, 72, 4),
    resized(input, SIZES.placeholder, 40, 2),
    sharp(input, { failOn: 'none' }).metadata(),
  ]);
  const rotated = (meta.orientation ?? 1) >= 5;
  return {
    thumb,
    placeholder: tiny.toString('base64'),
    width: (rotated ? meta.height : meta.width) ?? 0,
    height: (rotated ? meta.width : meta.height) ?? 0,
  };
}

/** The three stored sizes of a full picture. Throws when the bytes are not an image. */
export async function processPhoto(input: Buffer): Promise<ProcessedPhoto> {
  const [small, view] = await Promise.all([makeThumb(input), resized(input, SIZES.view, 80, 4)]);
  if (!small.width || !small.height) throw new Error('Not a readable image');
  return { ...small, view };
}

/**
 * Stores an uploaded or downloaded original with its view copy and thumbnail,
 * and returns the photo record. The original is written exactly as received.
 */
export async function storePhoto(
  original: Buffer,
  extra: Pick<PhotoDoc, 'takenAt' | 'legacyUrl' | 'clientId'> & { id: string; key?: string },
): Promise<PhotoDoc> {
  const processed = await processPhoto(original);
  const key = extra.key ?? newKey('p', extra.takenAt ?? new Date());
  await Promise.all([
    saveFile(key + PHOTO_SUFFIX.original, original),
    saveFile(key + PHOTO_SUFFIX.view, processed.view),
    saveFile(key + PHOTO_SUFFIX.thumb, processed.thumb),
  ]);
  return {
    id: extra.id,
    state: 'ready',
    key,
    w: processed.width,
    h: processed.height,
    ph: processed.placeholder,
    takenAt: extra.takenAt,
    ...(extra.legacyUrl ? { legacyUrl: extra.legacyUrl } : {}),
    ...(extra.clientId ? { clientId: extra.clientId } : {}),
  };
}
