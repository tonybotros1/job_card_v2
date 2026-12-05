import { randomBytes } from 'node:crypto';
import { mkdir, rename, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';

import { config } from '../config.js';
import type { FileDoc, PhotoDoc } from '../domain.js';

/**
 * Files live under `FILES_DIR` and are served straight from disk by the web
 * server, with a one-year cache. Names are long random strings, so an address
 * works like a private link (the same model the old download links used) and a
 * file never changes once written.
 *
 *   p/2026/12/<key>_t.webp   thumbnail  (lists and grids)
 *   p/2026/12/<key>_v.webp   view copy  (opening a photo)
 *   p/2026/12/<key>_o.jpg    original   (only on request)
 *   s/2026/12/<key>.png      signature
 *   v/2026/12/<key>.mp4      video
 */
export const PHOTO_SUFFIX = { thumb: '_t.webp', view: '_v.webp', original: '_o.jpg' } as const;

function monthFolder(date: Date): string {
  const y = date.getUTCFullYear();
  const m = String(date.getUTCMonth() + 1).padStart(2, '0');
  return `${y}/${m}`;
}

/** A new, unguessable path stem: `<kind>/<yyyy>/<mm>/<32 hex>`. */
export function newKey(kind: 'p' | 's' | 'v', date = new Date()): string {
  return `${kind}/${monthFolder(date)}/${randomBytes(16).toString('hex')}`;
}

function absolute(relative: string): string {
  const full = path.resolve(config.filesDir, relative);
  const root = path.resolve(config.filesDir);
  if (!full.startsWith(root + path.sep)) throw new Error('Path escapes the files folder');
  return full;
}

/** Writes a file in one step (temporary name, then rename), creating folders. */
export async function saveFile(relative: string, data: Buffer): Promise<void> {
  const target = absolute(relative);
  await mkdir(path.dirname(target), { recursive: true });
  const temporary = `${target}.${randomBytes(4).toString('hex')}.tmp`;
  await writeFile(temporary, data);
  await rename(temporary, target);
}

export async function removeFile(relative: string): Promise<void> {
  await rm(absolute(relative), { force: true });
}

export const fileUrl = (relative: string) => `${config.filesPublicUrl}/${relative}`;

/** Addresses of a photo in its three sizes, wherever each one currently lives. */
export function photoUrls(photo: PhotoDoc): { t: string; v: string; o: string } {
  const legacy = photo.legacyUrl ?? '';
  if (photo.state === 'ready' && photo.key) {
    return {
      t: fileUrl(photo.key + PHOTO_SUFFIX.thumb),
      v: fileUrl(photo.key + PHOTO_SUFFIX.view),
      o: fileUrl(photo.key + PHOTO_SUFFIX.original),
    };
  }
  if (photo.state === 'thumb' && photo.key) {
    return { t: fileUrl(photo.key + PHOTO_SUFFIX.thumb), v: legacy, o: legacy };
  }
  return { t: legacy, v: legacy, o: legacy };
}

export function docUrl(file: FileDoc | undefined): string {
  if (!file) return '';
  return file.path ? fileUrl(file.path) : (file.legacyUrl ?? '');
}

/** Deletes every local file of a photo. Files still at the old address are not touched. */
export async function removePhotoFiles(photo: PhotoDoc): Promise<void> {
  if (!photo.key) return;
  await Promise.all(Object.values(PHOTO_SUFFIX).map((suffix) => removeFile(photo.key + suffix)));
}
