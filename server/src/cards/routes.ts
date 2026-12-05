import { randomBytes } from 'node:crypto';

import type { FastifyInstance, FastifyRequest } from 'fastify';
import { ObjectId, type Filter } from 'mongodb';
import { z } from 'zod';

import { branchForWrite, branchScope, canAccessBranch, parseId, requireUser } from '../auth/guard.js';
import { config } from '../config.js';
import { cols } from '../db.js';
import { STAGES, type CardDoc, type EventType, type PhotoDoc, type TrashDoc } from '../domain.js';
import { Errors } from '../errors.js';
import { storePhoto } from '../files/images.js';
import { newKey, removeFile, removePhotoFiles, saveFile } from '../files/storage.js';
import { readUpload, streamUploadTo } from '../files/upload.js';
import { notifyNewCard } from '../push/notify.js';
import { hub } from '../realtime/hub.js';
import { cardDto, cardListDto, LIST_PROJECTION, photoDto, type CardListDoc } from './dto.js';
import { splitLegacyVehicle, vehicleTitle } from '../vehicles/split.js';
import { clean, derivedFields, plateKeyOf, searchFilter, vinKeyOf } from './text.js';

const text = (max: number) =>
  z
    .string()
    .max(max * 2)
    .transform((value) => clean(value).slice(0, max));

/** Everything staff type on a card. */
const cardFields = z.object({
  customerName: text(120),
  phone: text(40),
  email: text(120),
  brand: text(60),
  model: text(80),
  trim: text(60),
  year: text(10),
  plate: text(40),
  mileage: text(20),
  chassis: text(40),
  color: text(40),
  receivedOn: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Use the form YYYY-MM-DD'),
  // Comments keep their line breaks.
  comments: z.string().max(5000).transform((value) => value.replace(/\r\n/g, '\n').trim()),
  fuel: z.number().min(0).max(100),
});

const createBody = cardFields
  .partial()
  .extend({
    clientId: z.string().min(8).max(64).optional(),
    branch: z.string().optional(),
    /** When the card was written on the phone, if it was saved offline. */
    createdAt: z.iso.datetime().optional(),
  });

const updateBody = cardFields.partial();
const stageBody = z.object({ stage: z.enum(STAGES) });

const listQuery = z.object({
  status: z.enum(['open', 'finished']),
  q: z.string().max(100).optional(),
  cursor: z.string().max(60).optional(),
  branch: z.string().optional(),
});

const lookupQuery = z.object({
  plate: z.string().max(40).optional(),
  vin: z.string().max(40).optional(),
  exclude: z.string().optional(),
});

const SEARCH_LIMIT = 200;
const DUBAI_OFFSET_MS = 4 * 3_600_000;
const DAY_MS = 86_400_000;

const titleOf = (card: Pick<CardDoc, 'brand' | 'model' | 'trim' | 'year'>) => vehicleTitle(card) || 'Untitled card';

/**
 * An app from before the four-field form sends brand and model together and
 * the year as "model", and knows nothing of trim and year: its vehicle is
 * split here, so every card is stored the same way.
 */
function vehicleOf<T extends { brand?: string; model?: string; trim?: string; year?: string }>(
  body: T,
  stored?: Pick<CardDoc, 'brand' | 'model'>,
): T {
  if (body.trim !== undefined || body.year !== undefined) return body;
  if (body.brand === undefined || body.model === undefined) return body;
  // It sends back the brand and model it was shown: the vehicle was not edited,
  // so the trim and year it never saw must stay.
  if (stored && body.brand === stored.brand && body.model === stored.model) {
    const { brand: _brand, model: _model, ...rest } = body;
    return rest as T;
  }
  return { ...body, ...splitLegacyVehicle(body.brand, body.model) };
}

const today = () => new Date(Date.now() + DUBAI_OFFSET_MS).toISOString().slice(0, 10);

function encodeCursor(card: CardListDoc): string {
  return `${card.createdAt.getTime()}_${card._id.toHexString()}`;
}

function cursorFilter(cursor: string): Filter<CardDoc> {
  const [ms, id] = cursor.split('_');
  const at = new Date(Number(ms));
  if (!id || Number.isNaN(at.getTime()) || !ObjectId.isValid(id)) throw Errors.badRequest('Invalid cursor');
  return { $or: [{ createdAt: { $lt: at } }, { createdAt: at, _id: { $lt: new ObjectId(id) } }] };
}

async function loadCard(request: FastifyRequest): Promise<CardDoc> {
  const { id } = request.params as { id: string };
  const card = await cols.cards.findOne({ _id: parseId(id, 'card') });
  // A card of another branch is reported exactly like a missing one.
  if (!card || !canAccessBranch(request.user, card.branchId)) throw Errors.notFound('This card no longer exists');
  return card;
}

async function record(
  card: Pick<CardDoc, '_id' | 'branchId'>,
  type: EventType,
  by: ObjectId,
  data?: Record<string, unknown>,
): Promise<void> {
  await cols.events.insertOne({ _id: new ObjectId(), cardId: card._id, branchId: card.branchId, type, by, at: new Date(), data });
}

function announce(card: Pick<CardDoc, '_id' | 'branchId' | 'brand' | 'model' | 'trim' | 'year'>, action: 'created' | 'updated' | 'deleted', by: string) {
  hub.cardChanged(card.branchId, { action, id: card._id.toHexString(), title: titleOf(card), by });
}

function parseDate(value: string | undefined): Date | undefined {
  if (!value) return undefined;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? undefined : date;
}

export async function cardRoutes(app: FastifyInstance): Promise<void> {
  app.addHook('preHandler', requireUser);

  // ---- Lists and search -------------------------------------------------------
  app.get('/cards', async (request) => {
    const query = listQuery.parse(request.query);
    const scope: Filter<CardDoc> = { ...branchScope(request.user, query.branch), open: query.status === 'open' };
    const words = query.q ? searchFilter(query.q) : [];

    if (words.length > 0) {
      const found = await cols.cards
        .find({ ...scope, $and: words })
        .sort({ createdAt: -1 })
        .limit(SEARCH_LIMIT)
        .project<CardListDoc>(LIST_PROJECTION)
        .toArray();
      return { items: found.map(cardListDto), nextCursor: null, total: found.length };
    }

    const page = await cols.cards
      .find(query.cursor ? { $and: [scope, cursorFilter(query.cursor)] } : scope)
      .sort({ createdAt: -1, _id: -1 })
      .limit(config.cardsPageSize + 1)
      .project<CardListDoc>(LIST_PROJECTION)
      .toArray();
    const hasMore = page.length > config.cardsPageSize;
    const items = hasMore ? page.slice(0, config.cardsPageSize) : page;
    const last = items.at(-1);
    return {
      items: items.map(cardListDto),
      nextCursor: hasMore && last ? encodeCursor(last) : null,
      // The total is only needed with the first page.
      total: query.cursor ? null : await cols.cards.countDocuments(scope),
    };
  });

  app.get('/stats', async (request) => {
    const { branch } = z.object({ branch: z.string().optional() }).parse(request.query);
    const scope = branchScope(request.user, branch);
    const dayStart = new Date(Math.floor((Date.now() + DUBAI_OFFSET_MS) / DAY_MS) * DAY_MS - DUBAI_OFFSET_MS);
    // Weeks start on Monday.
    const weekday = (new Date(dayStart.getTime() + DUBAI_OFFSET_MS).getUTCDay() + 6) % 7;
    const weekStart = new Date(dayStart.getTime() - weekday * DAY_MS);
    const [open, finished, receivedToday, receivedThisWeek, recent] = await Promise.all([
      cols.cards.countDocuments({ ...scope, open: true }),
      cols.cards.countDocuments({ ...scope, open: false }),
      cols.cards.countDocuments({ ...scope, createdAt: { $gte: dayStart } }),
      cols.cards.countDocuments({ ...scope, createdAt: { $gte: weekStart } }),
      cols.cards.find(scope).sort({ createdAt: -1 }).limit(8).project<CardListDoc>(LIST_PROJECTION).toArray(),
    ]);
    return { open, finished, receivedToday, receivedThisWeek, recent: recent.map(cardListDto) };
  });

  /** Earlier visits of a car, found by plate or chassis number. */
  app.get('/vehicles/lookup', async (request) => {
    const query = lookupQuery.parse(request.query);
    const keys: Filter<CardDoc>[] = [];
    const plateKey = plateKeyOf(query.plate ?? '');
    const vinKey = vinKeyOf(query.vin ?? '');
    if (plateKey) keys.push({ plateKey });
    if (vinKey) keys.push({ vinKey });
    if (keys.length === 0) return { visits: [], latest: null };

    const filter: Filter<CardDoc> = { ...branchScope(request.user), $or: keys };
    if (query.exclude) filter._id = { $ne: parseId(query.exclude, 'card') };
    const visits = await cols.cards.find(filter).sort({ createdAt: -1 }).limit(20).toArray();
    const latest = visits[0];
    return {
      visits: visits.map(cardListDto),
      // What the form can fill in for a returning car.
      latest: latest
        ? {
            customerName: latest.customerName,
            phone: latest.phone,
            email: latest.email,
            brand: latest.brand,
            model: latest.model,
            trim: latest.trim ?? '',
            year: latest.year ?? '',
            color: latest.color,
            plate: latest.plate,
            chassis: latest.chassis,
          }
        : null,
    };
  });

  // ---- One card ---------------------------------------------------------------
  app.get('/cards/:id', async (request) => cardDto(await loadCard(request)));

  app.post('/cards', async (request, reply) => {
    const body = vehicleOf(createBody.parse(request.body));
    if (body.clientId) {
      // A retry of a card the phone already sent: answer with the stored one.
      const existing = await cols.cards.findOne({ clientId: body.clientId });
      if (existing && canAccessBranch(request.user, existing.branchId)) return cardDto(existing);
    }
    const branchId = branchForWrite(request.user, body.branch);
    if (!(await cols.branches.findOne({ _id: branchId }))) throw Errors.badRequest('Unknown branch');

    const now = new Date();
    const createdAt = parseDate(body.createdAt) ?? now;
    const typed = {
      customerName: body.customerName ?? '',
      phone: body.phone ?? '',
      email: body.email ?? '',
      brand: body.brand ?? '',
      model: body.model ?? '',
      trim: body.trim ?? '',
      year: body.year ?? '',
      plate: body.plate ?? '',
      mileage: body.mileage ?? '',
      chassis: body.chassis ?? '',
      color: body.color ?? '',
      receivedOn: body.receivedOn ?? today(),
      comments: body.comments ?? '',
      fuel: body.fuel ?? 0,
    };
    const card: CardDoc = {
      _id: new ObjectId(),
      ...(body.clientId ? { clientId: body.clientId } : {}),
      branchId,
      ...typed,
      stage: 'received',
      open: true,
      stageHistory: [{ stage: 'received', at: createdAt, by: request.user.id }],
      photos: [],
      photoCount: 0,
      ...derivedFields(typed),
      // Never in the future, so a phone with a wrong clock cannot pin a card to the top.
      createdAt: createdAt > now ? now : createdAt,
      updatedAt: now,
      createdBy: request.user.id,
      updatedBy: request.user.id,
    };
    try {
      await cols.cards.insertOne(card);
    } catch (error) {
      // Two retries arrived together: the unique clientId index lets one through.
      const existing = body.clientId ? await cols.cards.findOne({ clientId: body.clientId }) : null;
      if (existing) return cardDto(existing);
      throw error;
    }
    await record(card, 'card.created', request.user.id);
    announce(card, 'created', request.user.name);
    // Phones whose app is closed hear about it too; the reply does not wait for that.
    void notifyNewCard(card, request.user.sessionId);
    return reply.code(201).send(await cardDto(card));
  });

  app.patch('/cards/:id', async (request) => {
    const card = await loadCard(request);
    const changes = vehicleOf(updateBody.parse(request.body), card);
    const merged = { ...card, ...changes };
    const updated = await cols.cards.findOneAndUpdate(
      { _id: card._id },
      { $set: { ...changes, ...derivedFields(merged), updatedAt: new Date(), updatedBy: request.user.id } },
      { returnDocument: 'after' },
    );
    if (!updated) throw Errors.notFound('This card no longer exists');
    await record(card, 'card.updated', request.user.id, { fields: Object.keys(changes) });
    announce(updated, 'updated', request.user.name);
    return cardDto(updated);
  });

  app.post('/cards/:id/stage', async (request) => {
    const card = await loadCard(request);
    const { stage } = stageBody.parse(request.body);
    if (stage === card.stage) return cardDto(card);
    const now = new Date();
    const updated = await cols.cards.findOneAndUpdate(
      { _id: card._id },
      {
        $set: { stage, open: stage !== 'delivered', updatedAt: now, updatedBy: request.user.id },
        $push: { stageHistory: { stage, at: now, by: request.user.id } },
      },
      { returnDocument: 'after' },
    );
    if (!updated) throw Errors.notFound('This card no longer exists');
    await record(card, 'card.stage', request.user.id, { from: card.stage, to: stage });
    announce(updated, 'updated', request.user.name);
    return cardDto(updated);
  });

  app.delete('/cards/:id', async (request) => {
    const card = await loadCard(request);
    const now = new Date();
    const base = {
      branchId: card.branchId,
      cardId: card._id,
      cardTitle: titleOf(card),
      plate: card.plate,
      deletedAt: now,
      deletedBy: request.user.id,
    };
    // The files are kept for an admin to review under "Old data".
    const leftovers: TrashDoc[] = card.photos.map((photo) => ({ _id: new ObjectId(), kind: 'photo', photo, ...base }));
    if (card.signature?.path) leftovers.push({ _id: new ObjectId(), kind: 'signature', file: card.signature, ...base });
    if (card.video?.path) leftovers.push({ _id: new ObjectId(), kind: 'video', file: card.video, ...base });
    if (leftovers.length > 0) await cols.trash.insertMany(leftovers);
    await cols.cards.deleteOne({ _id: card._id });
    await record(card, 'card.deleted', request.user.id, {
      title: base.cardTitle,
      plate: card.plate,
      customerName: card.customerName,
      receivedOn: card.receivedOn,
    });
    announce(card, 'deleted', request.user.name);
    return { ok: true };
  });

  // ---- Photos -----------------------------------------------------------------
  app.post('/cards/:id/photos', async (request, reply) => {
    const card = await loadCard(request);
    const upload = await readUpload(request, config.maxPhotoBytes);
    const clientId = upload.fields.clientId?.slice(0, 64) || undefined;
    const already = clientId ? card.photos.find((photo) => photo.clientId === clientId) : undefined;
    if (already) return photoDto(already);

    let photo: PhotoDoc;
    try {
      photo = await storePhoto(upload.buffer, {
        id: randomBytes(8).toString('hex'),
        takenAt: parseDate(upload.fields.takenAt) ?? new Date(),
        clientId,
      });
    } catch {
      throw Errors.badRequest('This file is not a picture', 'NOT_AN_IMAGE');
    }

    const result = await cols.cards.updateOne(
      { _id: card._id, ...(clientId ? { 'photos.clientId': { $ne: clientId } } : {}) },
      {
        // Photos stay in the order they were taken, whatever order the uploads finish in.
        $push: { photos: { $each: [photo], $sort: { takenAt: 1 } } },
        $inc: { photoCount: 1 },
        $set: { updatedAt: new Date(), updatedBy: request.user.id },
      },
    );
    if (result.modifiedCount === 0) {
      // Either the same upload won a race, or the card was deleted meanwhile.
      await removePhotoFiles(photo);
      const fresh = await cols.cards.findOne({ _id: card._id });
      const stored = fresh?.photos.find((p) => clientId && p.clientId === clientId);
      if (stored) return photoDto(stored);
      throw Errors.notFound('This card no longer exists');
    }
    await record(card, 'photo.added', request.user.id, { photoId: photo.id });
    announce(card, 'updated', request.user.name);
    return reply.code(201).send(photoDto(photo));
  });

  app.delete('/cards/:id/photos/:photoId', async (request) => {
    const card = await loadCard(request);
    const { photoId } = request.params as { photoId: string };
    const photo = card.photos.find((p) => p.id === photoId);
    if (!photo) return { ok: true };
    const result = await cols.cards.updateOne(
      { _id: card._id, 'photos.id': photoId },
      { $pull: { photos: { id: photoId } }, $inc: { photoCount: -1 }, $set: { updatedAt: new Date(), updatedBy: request.user.id } },
    );
    if (result.modifiedCount === 1) {
      await cols.trash.insertOne({
        _id: new ObjectId(),
        kind: 'photo',
        photo,
        branchId: card.branchId,
        cardId: card._id,
        cardTitle: titleOf(card),
        plate: card.plate,
        deletedAt: new Date(),
        deletedBy: request.user.id,
      });
      await record(card, 'photo.removed', request.user.id, { photoId });
      announce(card, 'updated', request.user.name);
    }
    return { ok: true };
  });

  // ---- Signature and video ----------------------------------------------------
  app.post('/cards/:id/signature', async (request) => {
    const card = await loadCard(request);
    const upload = await readUpload(request, 2 * 1024 * 1024);
    const path = `${newKey('s')}.png`;
    await saveFile(path, upload.buffer);
    await cols.cards.updateOne(
      { _id: card._id },
      { $set: { signature: { path }, updatedAt: new Date(), updatedBy: request.user.id } },
    );
    // A replaced signature has no further use.
    if (card.signature?.path) await removeFile(card.signature.path);
    announce(card, 'updated', request.user.name);
    return { ok: true };
  });

  app.post('/cards/:id/video', async (request) => {
    const card = await loadCard(request);
    const path = `${newKey('v')}.mp4`;
    await streamUploadTo(request, path, config.maxVideoBytes);
    await cols.cards.updateOne(
      { _id: card._id },
      { $set: { video: { path }, updatedAt: new Date(), updatedBy: request.user.id } },
    );
    if (card.video?.path) await removeFile(card.video.path);
    announce(card, 'updated', request.user.name);
    return { ok: true };
  });

  app.delete('/cards/:id/video', async (request) => {
    const card = await loadCard(request);
    await cols.cards.updateOne(
      { _id: card._id },
      { $unset: { video: '' }, $set: { updatedAt: new Date(), updatedBy: request.user.id } },
    );
    if (card.video?.path) await removeFile(card.video.path);
    announce(card, 'updated', request.user.name);
    return { ok: true };
  });
}
