import { createHash } from 'node:crypto';

import { ObjectId } from 'mongodb';

import { clean, derivedFields } from '../cards/text.js';
import type { CardDoc, PhotoDoc, StageChange } from '../domain.js';
import { splitLegacyVehicle } from '../vehicles/split.js';

/** A card as exported from the old Firestore database (see tools/export-firebase.mjs). */
export interface LegacyCard {
  id: string;
  user_id?: string;
  status?: boolean;
  timestamp?: string;
  editing_time?: string;
  customer_name?: string;
  phone_number?: string;
  email_address?: string;
  car_brand?: string;
  car_model?: string;
  plate_number?: string;
  car_mileage?: string | number;
  chassis_number?: string;
  color?: string;
  date?: string;
  comments?: string;
  fuel_amount?: number;
  customer_signature?: string;
  car_images?: string[];
}

/** File name stem of an old photo link: `…/o/car_pictures%2F1791875661752.jpg?…` -> `1791875661752`. */
export function legacyStem(url: string): string | null {
  try {
    const name = decodeURIComponent(new URL(url).pathname).split('/').pop() ?? '';
    const stem = name.replace(/\.[^.]+$/, '');
    return stem || null;
  } catch {
    return null;
  }
}

/** Old photos are named by the millisecond they were taken. */
function takenAtOf(url: string): Date | undefined {
  const ms = Number(legacyStem(url));
  return Number.isInteger(ms) && ms > 1_000_000_000_000 && ms < 4_102_444_800_000 ? new Date(ms) : undefined;
}

/** Stable id for an old photo, so importing twice never duplicates it. */
export const legacyPhotoId = (url: string) => createHash('sha1').update(url.split('?')[0] ?? url).digest('hex').slice(0, 16);

function parseDate(value: string | undefined): Date | undefined {
  if (!value) return undefined;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? undefined : date;
}

function dayOf(value: string | undefined, fallback: Date): string {
  const text = clean(value);
  return /^\d{4}-\d{2}-\d{2}$/.test(text) ? text : fallback.toISOString().slice(0, 10);
}

/**
 * Turns an old card into the new shape. Photos start as `legacy` (still at
 * their old address); `known` carries over photos that were already copied by
 * an earlier run, and `exists` (when given) says which old photo files are
 * still there, so links to deleted files are dropped.
 */
export function cardFromLegacy(
  legacy: LegacyCard,
  branchId: ObjectId,
  known: PhotoDoc[] = [],
  exists?: (stem: string) => boolean,
): Omit<CardDoc, '_id'> {
  const createdAt = parseDate(legacy.timestamp) ?? new Date(0);
  const editedAt = parseDate(legacy.editing_time);
  const open = legacy.status === true;
  const knownByUrl = new Map(known.filter((p) => p.legacyUrl).map((p) => [p.legacyUrl!, p]));

  const photos: PhotoDoc[] = [];
  const seen = new Set<string>();
  for (const url of legacy.car_images ?? []) {
    if (typeof url !== 'string' || !url.startsWith('http') || seen.has(url)) continue;
    seen.add(url);
    const copied = knownByUrl.get(url);
    const stem = legacyStem(url);
    // A link to a file that was deleted long ago is dropped, unless a copy is already here.
    if (exists && stem && !exists(stem) && (!copied || copied.state === 'legacy')) continue;
    photos.push(copied ?? { id: legacyPhotoId(url), state: 'legacy', legacyUrl: url, takenAt: takenAtOf(url) });
  }

  const typed = {
    customerName: clean(legacy.customer_name),
    phone: clean(legacy.phone_number),
    email: clean(legacy.email_address),
    // The old app kept brand and model together and the year in "car_model".
    ...splitLegacyVehicle(clean(legacy.car_brand), clean(legacy.car_model)),
    plate: clean(legacy.plate_number),
    mileage: clean(legacy.car_mileage),
    chassis: clean(legacy.chassis_number),
    color: clean(legacy.color),
    receivedOn: dayOf(legacy.date, createdAt),
    comments: String(legacy.comments ?? '').replace(/\r\n/g, '\n').trim(),
    fuel: Math.min(100, Math.max(0, Number(legacy.fuel_amount) || 0)),
  };

  const stageHistory: StageChange[] = [{ stage: 'received', at: createdAt }];
  // The old app only knew "finished"; its last edit is the best finish time there is.
  if (!open && editedAt) stageHistory.push({ stage: 'delivered', at: editedAt });

  const signature = clean(legacy.customer_signature);
  return {
    legacyId: legacy.id,
    branchId,
    ...typed,
    stage: open ? 'received' : 'delivered',
    open,
    stageHistory,
    photos,
    photoCount: photos.length,
    ...(signature.startsWith('http') ? { signature: { legacyUrl: signature } } : {}),
    ...derivedFields(typed),
    createdAt,
    updatedAt: editedAt && editedAt > createdAt ? editedAt : createdAt,
  };
}
