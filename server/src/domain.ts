import type { ObjectId } from 'mongodb';

/** Where a car is in the workshop. A card is "open" until it is delivered. */
export const STAGES = [
  'received',
  'diagnosing',
  'waiting_parts',
  'in_repair',
  'ready',
  'delivered',
] as const;
export type Stage = (typeof STAGES)[number];

export const ROLES = ['admin', 'staff'] as const;
export type Role = (typeof ROLES)[number];

export interface BranchDoc {
  _id: ObjectId;
  name: string;
  /** Firebase user id the branch's cards were stored under before the move. */
  legacyUserId?: string;
  createdAt: Date;
}

export interface UserDoc {
  _id: ObjectId;
  /** Sign-in name, stored lower-case. */
  username: string;
  name: string;
  passwordHash: string;
  role: Role;
  /** Staff belong to one branch; admins see every branch. */
  branchId: ObjectId | null;
  active: boolean;
  createdAt: Date;
  updatedAt: Date;
}

export interface SessionDoc {
  _id: ObjectId;
  userId: ObjectId;
  tokenHash: string;
  /** Previous token, accepted for a short grace period after rotation. */
  prevTokenHash?: string;
  rotatedAt?: Date;
  client: string;
  device?: string;
  /** Where push notifications for this phone are sent (Firebase Cloud Messaging token). */
  pushToken?: string;
  createdAt: Date;
  lastUsedAt: Date;
  expiresAt: Date;
}

/**
 * One photo of a card.
 * - `ready`  : thumbnail, view copy and original are on this server.
 * - `thumb`  : only the thumbnail is here; the full picture is still at `legacyUrl`.
 * - `legacy` : nothing is here yet; everything loads from `legacyUrl`.
 */
export interface PhotoDoc {
  id: string;
  state: 'ready' | 'thumb' | 'legacy';
  /** Path stem under the files folder, e.g. `p/2026/12/3f9c…` (no size suffix). */
  key?: string;
  w?: number;
  h?: number;
  /** Tiny blurred preview (base64 WebP) shown while the thumbnail loads. */
  ph?: string;
  takenAt?: Date;
  legacyUrl?: string;
  /** Set by the phone so a retried upload is not stored twice. */
  clientId?: string;
}

/** A signature or video: stored here (`path`) or still at its old address. */
export interface FileDoc {
  path?: string;
  legacyUrl?: string;
}

export interface StageChange {
  stage: Stage;
  at: Date;
  by?: ObjectId;
}

export interface CardDoc {
  _id: ObjectId;
  /** Firestore document id of a card moved from the old system. */
  legacyId?: string;
  /** Set by the phone so a card saved offline is created only once. */
  clientId?: string;
  branchId: ObjectId;

  customerName: string;
  phone: string;
  email: string;
  /** The make: "GMC". */
  brand: string;
  /** "Sierra". (Before the four-field form this held the year.) */
  model: string;
  /** "Denali"; often empty. */
  trim: string;
  /** Model year as typed, "2018"; empty when not known. */
  year: string;
  plate: string;
  mileage: string;
  chassis: string;
  color: string;
  /** Day the car was received, `YYYY-MM-DD`, as typed on the card. */
  receivedOn: string;
  comments: string;
  /** Fuel level, 0–100. */
  fuel: number;

  stage: Stage;
  /** `stage !== 'delivered'`, kept as a field so lists use one index. */
  open: boolean;
  stageHistory: StageChange[];

  photos: PhotoDoc[];
  photoCount: number;
  signature?: FileDoc;
  video?: FileDoc;

  /** Lower-case text the search box matches against. */
  search: string;
  /** Plate and chassis reduced to letters and digits, for vehicle history. */
  plateKey: string;
  vinKey: string;

  createdAt: Date;
  updatedAt: Date;
  createdBy?: ObjectId;
  updatedBy?: ObjectId;
}

export type EventType =
  | 'card.created'
  | 'card.updated'
  | 'card.stage'
  | 'card.deleted'
  | 'photo.added'
  | 'photo.removed';

/** Who did what to a card, and when. Append-only. */
export interface EventDoc {
  _id: ObjectId;
  cardId: ObjectId;
  branchId: ObjectId;
  type: EventType;
  by?: ObjectId;
  at: Date;
  data?: Record<string, unknown>;
}

/**
 * A file that no card uses any more (its card was deleted or the photo was
 * removed). It stays on disk until an admin deletes it from "Old data".
 */
export interface TrashDoc {
  _id: ObjectId;
  branchId: ObjectId;
  kind: 'photo' | 'signature' | 'video';
  photo?: PhotoDoc;
  file?: FileDoc;
  cardId: ObjectId;
  cardTitle: string;
  plate: string;
  deletedAt: Date;
  deletedBy?: ObjectId;
}
