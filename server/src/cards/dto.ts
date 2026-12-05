import type { ObjectId } from 'mongodb';

import { cols } from '../db.js';
import type { CardDoc, PhotoDoc } from '../domain.js';
import { docUrl, photoUrls } from '../files/storage.js';

export function photoDto(photo: PhotoDoc) {
  return {
    id: photo.id,
    ...photoUrls(photo),
    w: photo.w ?? 0,
    h: photo.h ?? 0,
    ph: photo.ph ?? '',
    takenAt: photo.takenAt?.toISOString() ?? null,
  };
}

/** Fields a list needs; `photos` holds at most the first photo. */
export type CardListDoc = Pick<
  CardDoc,
  | '_id'
  | 'branchId'
  | 'customerName'
  | 'brand'
  | 'model'
  | 'trim'
  | 'year'
  | 'plate'
  | 'color'
  | 'receivedOn'
  | 'stage'
  | 'open'
  | 'photos'
  | 'photoCount'
  | 'createdAt'
>;

/** Mongo projection that produces a [CardListDoc]. */
export const LIST_PROJECTION = {
  branchId: 1,
  customerName: 1,
  brand: 1,
  model: 1,
  trim: 1,
  year: 1,
  plate: 1,
  color: 1,
  receivedOn: 1,
  stage: 1,
  open: 1,
  photoCount: 1,
  createdAt: 1,
  photos: { $slice: 1 },
} as const;

export function cardListDto(card: CardListDoc) {
  const cover = card.photos[0];
  return {
    id: card._id.toHexString(),
    branchId: card.branchId.toHexString(),
    customerName: card.customerName,
    brand: card.brand,
    model: card.model,
    trim: card.trim ?? '',
    year: card.year ?? '',
    plate: card.plate,
    color: card.color,
    receivedOn: card.receivedOn,
    stage: card.stage,
    open: card.open,
    photoCount: card.photoCount,
    cover: cover ? photoDto(cover) : null,
    createdAt: card.createdAt.toISOString(),
  };
}

// Names for "who did it" lines. Users change rarely, so a short cache is enough.
let names = new Map<string, string>();
let namesLoadedAt = 0;

async function userName(id: ObjectId | undefined): Promise<string | null> {
  if (!id) return null;
  if (Date.now() - namesLoadedAt > 60_000) {
    const users = await cols.users.find({}, { projection: { name: 1 } }).toArray();
    names = new Map(users.map((u) => [u._id.toHexString(), u.name]));
    namesLoadedAt = Date.now();
  }
  return names.get(id.toHexString()) ?? null;
}

export async function cardDto(card: CardDoc) {
  return {
    ...cardListDto(card),
    phone: card.phone,
    email: card.email,
    mileage: card.mileage,
    chassis: card.chassis,
    comments: card.comments,
    fuel: card.fuel,
    photos: card.photos.map(photoDto),
    signatureUrl: docUrl(card.signature),
    videoUrl: docUrl(card.video),
    stageHistory: await Promise.all(
      card.stageHistory.map(async (change) => ({
        stage: change.stage,
        at: change.at.toISOString(),
        by: await userName(change.by),
      })),
    ),
    createdBy: await userName(card.createdBy),
    updatedAt: card.updatedAt.toISOString(),
  };
}
