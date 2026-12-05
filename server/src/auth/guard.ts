import type { FastifyRequest } from 'fastify';
import { ObjectId, type Filter } from 'mongodb';

import type { CardDoc } from '../domain.js';
import { Errors } from '../errors.js';
import { verifyAccessToken, type AuthUser } from './tokens.js';

declare module 'fastify' {
  interface FastifyRequest {
    user: AuthUser;
  }
}

/** preHandler: the request must carry a valid access token. */
export async function requireUser(request: FastifyRequest): Promise<void> {
  const header = request.headers.authorization ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) throw Errors.unauthorized();
  request.user = await verifyAccessToken(token);
}

/** preHandler: signed in and an admin. */
export async function requireAdmin(request: FastifyRequest): Promise<void> {
  await requireUser(request);
  if (request.user.role !== 'admin') throw Errors.forbidden();
}

export function parseId(value: unknown, what = 'id'): ObjectId {
  if (typeof value !== 'string' || !ObjectId.isValid(value)) throw Errors.badRequest(`Invalid ${what}`);
  return new ObjectId(value);
}

/**
 * The cards a user may see: staff only their own branch; an admin every branch,
 * or one branch when `branch` is given.
 */
export function branchScope(user: AuthUser, branch?: string): Filter<CardDoc> {
  if (user.role === 'admin') return branch ? { branchId: parseId(branch, 'branch') } : {};
  if (!user.branchId) throw Errors.forbidden('This account has no branch');
  return { branchId: user.branchId };
}

/** The branch a new card belongs to. Admins must say which one. */
export function branchForWrite(user: AuthUser, branch?: string): ObjectId {
  if (user.role !== 'admin') {
    if (!user.branchId) throw Errors.forbidden('This account has no branch');
    return user.branchId;
  }
  if (!branch) throw Errors.badRequest('Choose a branch for this card', 'BRANCH_REQUIRED');
  return parseId(branch, 'branch');
}

export function canAccessBranch(user: AuthUser, branchId: ObjectId): boolean {
  return user.role === 'admin' || (user.branchId?.equals(branchId) ?? false);
}
