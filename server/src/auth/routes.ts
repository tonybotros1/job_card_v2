import type { FastifyInstance } from 'fastify';
import { z } from 'zod';

import { cols } from '../db.js';
import type { UserDoc } from '../domain.js';
import { Errors } from '../errors.js';
import { requireUser } from './guard.js';
import { hashPassword, passwordProblem, verifyAgainstNothing, verifyPassword } from './passwords.js';
import { endSession, refreshSession, startSession } from './tokens.js';

const loginBody = z.object({
  username: z.string().trim().min(1).max(100),
  password: z.string().min(1).max(200),
  client: z.enum(['android', 'web']).default('web'),
  device: z.string().trim().max(120).optional(),
});

const refreshBody = z.object({ refreshToken: z.string().min(20).max(200) });

const pushTokenBody = z.object({ token: z.string().min(20).max(4096) });

const passwordBody = z.object({
  current: z.string().min(1).max(200),
  next: z.string().min(1).max(200),
});

export async function userDto(user: UserDoc) {
  const branch = user.branchId ? await cols.branches.findOne({ _id: user.branchId }) : null;
  return {
    id: user._id.toHexString(),
    username: user.username,
    name: user.name,
    role: user.role,
    branch: branch ? { id: branch._id.toHexString(), name: branch.name } : null,
  };
}

export async function authRoutes(app: FastifyInstance): Promise<void> {
  app.post('/auth/login', { config: { rateLimit: { max: 10, timeWindow: '1 minute' } } }, async (request) => {
    const body = loginBody.parse(request.body);
    const user = await cols.users.findOne({ username: body.username.toLowerCase() });
    // Same reply for an unknown name and a wrong password.
    const ok = user
      ? await verifyPassword(body.password, user.passwordHash)
      : await verifyAgainstNothing(body.password);
    if (!user || !ok) throw Errors.unauthorized('Wrong user name or password', 'BAD_CREDENTIALS');
    if (!user.active) throw Errors.unauthorized('This account is switched off', 'ACCOUNT_DISABLED');
    const tokens = await startSession(user, body.client, body.device);
    return { ...tokens, user: await userDto(user) };
  });

  app.post('/auth/refresh', { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (request) => {
    const { refreshToken } = refreshBody.parse(request.body);
    const { tokens, user } = await refreshSession(refreshToken);
    return { ...tokens, user: await userDto(user) };
  });

  app.post('/auth/logout', { preHandler: requireUser }, async (request) => {
    await endSession(request.user.sessionId);
    return { ok: true };
  });

  app.get('/me', { preHandler: requireUser }, async (request) => {
    const user = await cols.users.findOne({ _id: request.user.id });
    if (!user || !user.active) throw Errors.unauthorized();
    const branches = user.role === 'admin' ? await cols.branches.find().sort({ name: 1 }).toArray() : [];
    return {
      user: await userDto(user),
      // Admins choose between branches; staff have exactly one.
      branches: branches.map((b) => ({ id: b._id.toHexString(), name: b.name })),
    };
  });

  // The phone tells the server where its notifications go. A token belongs to
  // one sign-in: signing out (or signing in as someone else) moves or removes it.
  app.put('/me/push-token', { preHandler: requireUser }, async (request) => {
    const { token } = pushTokenBody.parse(request.body);
    await cols.sessions.updateMany(
      { pushToken: token, _id: { $ne: request.user.sessionId } },
      { $unset: { pushToken: '' } },
    );
    await cols.sessions.updateOne({ _id: request.user.sessionId }, { $set: { pushToken: token } });
    return { ok: true };
  });

  app.delete('/me/push-token', { preHandler: requireUser }, async (request) => {
    await cols.sessions.updateOne({ _id: request.user.sessionId }, { $unset: { pushToken: '' } });
    return { ok: true };
  });

  app.post('/me/password', { preHandler: requireUser }, async (request) => {
    const body = passwordBody.parse(request.body);
    const user = await cols.users.findOne({ _id: request.user.id });
    if (!user || !(await verifyPassword(body.current, user.passwordHash))) {
      throw Errors.badRequest('The current password is not correct', 'BAD_CREDENTIALS');
    }
    const problem = passwordProblem(body.next);
    if (problem) throw Errors.badRequest(problem, 'WEAK_PASSWORD');
    await cols.users.updateOne(
      { _id: user._id },
      { $set: { passwordHash: await hashPassword(body.next), updatedAt: new Date() } },
    );
    // Every other device has to sign in again with the new password.
    await cols.sessions.deleteMany({ userId: user._id, _id: { $ne: request.user.sessionId } });
    return { ok: true };
  });
}
