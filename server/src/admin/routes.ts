import type { FastifyInstance } from 'fastify';
import { ObjectId, type Filter } from 'mongodb';
import { z } from 'zod';

import { parseId, requireAdmin } from '../auth/guard.js';
import { hashPassword, passwordProblem } from '../auth/passwords.js';
import { endAllSessions } from '../auth/tokens.js';
import { cols } from '../db.js';
import { ROLES, type TrashDoc, type UserDoc } from '../domain.js';
import { Errors } from '../errors.js';
import { docUrl, photoUrls, removeFile, removePhotoFiles } from '../files/storage.js';

const username = z
  .string()
  .trim()
  .toLowerCase()
  .regex(/^[a-z0-9._@-]{3,60}$/, 'Use 3–60 letters, digits, dot, dash or @');

const createUserBody = z.object({
  username,
  name: z.string().trim().min(1).max(80),
  password: z.string().min(1).max(200),
  role: z.enum(ROLES),
  branchId: z.string().nullable(),
});

const updateUserBody = z.object({
  name: z.string().trim().min(1).max(80).optional(),
  role: z.enum(ROLES).optional(),
  branchId: z.string().nullable().optional(),
  active: z.boolean().optional(),
  password: z.string().min(1).max(200).optional(),
});

const purgeBody = z.object({ ids: z.array(z.string()).min(1).max(2000) });

async function branchIdFor(role: UserDoc['role'], branch: string | null | undefined): Promise<ObjectId | null> {
  if (role === 'admin') return null;
  if (!branch) throw Errors.badRequest('Choose a branch for this employee', 'BRANCH_REQUIRED');
  const id = parseId(branch, 'branch');
  if (!(await cols.branches.findOne({ _id: id }))) throw Errors.badRequest('Unknown branch');
  return id;
}

function userRow(user: UserDoc, lastSeen: Date | undefined) {
  return {
    id: user._id.toHexString(),
    username: user.username,
    name: user.name,
    role: user.role,
    branchId: user.branchId?.toHexString() ?? null,
    active: user.active,
    createdAt: user.createdAt.toISOString(),
    lastSeenAt: lastSeen?.toISOString() ?? null,
  };
}

function trashRow(item: TrashDoc) {
  const urls = item.photo ? photoUrls(item.photo) : null;
  const file = docUrl(item.file);
  return {
    id: item._id.toHexString(),
    kind: item.kind,
    branchId: item.branchId.toHexString(),
    thumb: urls?.t ?? (item.kind === 'signature' ? file : ''),
    view: urls?.v ?? file,
    ph: item.photo?.ph ?? '',
    cardTitle: item.cardTitle,
    plate: item.plate,
    takenAt: item.photo?.takenAt?.toISOString() ?? null,
    deletedAt: item.deletedAt.toISOString(),
  };
}

export async function adminRoutes(app: FastifyInstance): Promise<void> {
  app.addHook('preHandler', requireAdmin);

  // ---- Employees --------------------------------------------------------------
  app.get('/admin/users', async () => {
    const [users, branches, sessions] = await Promise.all([
      cols.users.find().sort({ active: -1, name: 1 }).toArray(),
      cols.branches.find().sort({ name: 1 }).toArray(),
      cols.sessions
        .aggregate<{ _id: ObjectId; lastSeen: Date }>([{ $group: { _id: '$userId', lastSeen: { $max: '$lastUsedAt' } } }])
        .toArray(),
    ]);
    const lastSeen = new Map(sessions.map((s) => [s._id.toHexString(), s.lastSeen]));
    return {
      users: users.map((user) => userRow(user, lastSeen.get(user._id.toHexString()))),
      branches: branches.map((b) => ({ id: b._id.toHexString(), name: b.name })),
    };
  });

  app.post('/admin/users', async (request, reply) => {
    const body = createUserBody.parse(request.body);
    const problem = passwordProblem(body.password);
    if (problem) throw Errors.badRequest(problem, 'WEAK_PASSWORD');
    if (await cols.users.findOne({ username: body.username })) {
      throw Errors.conflict('This user name is already taken', 'USERNAME_TAKEN');
    }
    const now = new Date();
    const user: UserDoc = {
      _id: new ObjectId(),
      username: body.username,
      name: body.name,
      passwordHash: await hashPassword(body.password),
      role: body.role,
      branchId: await branchIdFor(body.role, body.branchId),
      active: true,
      createdAt: now,
      updatedAt: now,
    };
    await cols.users.insertOne(user);
    return reply.code(201).send(userRow(user, undefined));
  });

  app.patch('/admin/users/:id', async (request) => {
    const id = parseId((request.params as { id: string }).id, 'user');
    const body = updateUserBody.parse(request.body);
    const user = await cols.users.findOne({ _id: id });
    if (!user) throw Errors.notFound('This employee no longer exists');

    const isSelf = id.equals(request.user.id);
    if (isSelf && (body.active === false || (body.role && body.role !== 'admin'))) {
      throw Errors.badRequest('You cannot switch off or demote your own account', 'SELF_LOCKOUT');
    }

    const role = body.role ?? user.role;
    const set: Partial<UserDoc> = { updatedAt: new Date() };
    if (body.name !== undefined) set.name = body.name;
    if (body.role !== undefined) set.role = body.role;
    if (body.role !== undefined || body.branchId !== undefined) {
      set.branchId = await branchIdFor(role, body.branchId === undefined ? user.branchId?.toHexString() : body.branchId);
    }
    if (body.active !== undefined) set.active = body.active;
    if (body.password !== undefined) {
      const problem = passwordProblem(body.password);
      if (problem) throw Errors.badRequest(problem, 'WEAK_PASSWORD');
      set.passwordHash = await hashPassword(body.password);
    }
    await cols.users.updateOne({ _id: id }, { $set: set });

    // Switching someone off, a new password or a new role signs their devices out.
    const mustSignInAgain = body.active === false || body.password !== undefined || body.role !== undefined || body.branchId !== undefined;
    if (mustSignInAgain && !isSelf) await endAllSessions(id);

    const updated = await cols.users.findOne({ _id: id });
    return userRow(updated!, undefined);
  });

  // ---- Old data: files no card uses any more ------------------------------------
  app.get('/admin/trash', async (request) => {
    const { branch } = z.object({ branch: z.string().optional() }).parse(request.query);
    const filter: Filter<TrashDoc> = branch ? { branchId: parseId(branch, 'branch') } : {};
    const [items, total] = await Promise.all([
      cols.trash.find(filter).sort({ deletedAt: -1 }).limit(3000).toArray(),
      cols.trash.countDocuments(filter),
    ]);
    return { items: items.map(trashRow), total };
  });

  /** Deletes the chosen files for good. There is no way back from this. */
  app.post('/admin/trash/purge', async (request) => {
    const { ids } = purgeBody.parse(request.body);
    const items = await cols.trash.find({ _id: { $in: ids.map((id) => parseId(id, 'item')) } }).toArray();
    for (const item of items) {
      if (item.photo) await removePhotoFiles(item.photo);
      if (item.file?.path) await removeFile(item.file.path);
    }
    await cols.trash.deleteMany({ _id: { $in: items.map((item) => item._id) } });
    return { deleted: items.length };
  });
}
