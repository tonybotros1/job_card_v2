import type { ObjectId } from 'mongodb';

import { cols } from '../db.js';
import type { CardDoc } from '../domain.js';
import { vehicleTitle } from '../vehicles/split.js';
import { pushEnabled, sendPush, type PushMessage } from './fcm.js';

/** The notification for a new card: "Chevrolet Tahoe · A 12345". */
export function newCardMessage(
  card: Pick<CardDoc, '_id' | 'brand' | 'model' | 'plate'> & Partial<Pick<CardDoc, 'trim' | 'year'>>,
): PushMessage {
  const vehicle = vehicleTitle(card);
  const plate = card.plate.trim();
  return {
    title: 'New card added',
    body: vehicle ? (plate ? `${vehicle} · ${plate}` : vehicle) : plate || 'A new job card was added',
    data: { kind: 'new_card', cardId: card._id.toHexString() },
  };
}

/**
 * Tells every phone that may see the card's branch (its staff and every admin)
 * that a card was added, except the phone that added it. Runs after the reply
 * to the phone, so saving a card never waits for it; never throws.
 */
export async function notifyNewCard(card: CardDoc, fromSession: ObjectId): Promise<void> {
  try {
    if (!(await pushEnabled())) return;
    const users = await cols.users
      .find({ active: true, $or: [{ role: 'admin' }, { branchId: card.branchId }] }, { projection: { _id: 1 } })
      .toArray();
    const sessions = await cols.sessions
      .find(
        { userId: { $in: users.map((u) => u._id) }, pushToken: { $exists: true }, _id: { $ne: fromSession } },
        { projection: { pushToken: 1 } },
      )
      .toArray();
    const tokens = [...new Set(sessions.map((s) => s.pushToken).filter((t): t is string => !!t))];
    if (tokens.length === 0) return;

    const message = newCardMessage(card);
    const results = await Promise.all(tokens.map((token) => sendPush(token, message)));
    const dead = tokens.filter((_, index) => results[index] === 'dead');
    if (dead.length > 0) await cols.sessions.updateMany({ pushToken: { $in: dead } }, { $unset: { pushToken: '' } });
  } catch (error) {
    console.warn(`New-card notification failed: ${(error as Error).message}`);
  }
}
