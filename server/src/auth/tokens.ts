import { createHash, randomBytes } from 'node:crypto';

import { jwtVerify, SignJWT } from 'jose';
import { ObjectId } from 'mongodb';

import { config } from '../config.js';
import { cols } from '../db.js';
import type { Role, SessionDoc, UserDoc } from '../domain.js';
import { Errors } from '../errors.js';

/** What every authenticated request knows about its caller. */
export interface AuthUser {
  id: ObjectId;
  name: string;
  role: Role;
  branchId: ObjectId | null;
  sessionId: ObjectId;
}

const ISSUER = 'jobcard';

export async function signAccessToken(user: UserDoc, sessionId: ObjectId): Promise<string> {
  return new SignJWT({
    name: user.name,
    role: user.role,
    branch: user.branchId?.toHexString() ?? null,
    sid: sessionId.toHexString(),
  })
    .setProtectedHeader({ alg: 'HS256' })
    .setIssuer(ISSUER)
    .setSubject(user._id.toHexString())
    .setIssuedAt()
    .setExpirationTime(`${config.accessTokenTtlSeconds}s`)
    .sign(config.jwtSecret);
}

export async function verifyAccessToken(token: string): Promise<AuthUser> {
  try {
    const { payload } = await jwtVerify(token, config.jwtSecret, { issuer: ISSUER, algorithms: ['HS256'] });
    const branch = payload.branch as string | null;
    return {
      id: new ObjectId(payload.sub),
      name: String(payload.name ?? ''),
      role: payload.role as Role,
      branchId: branch ? new ObjectId(branch) : null,
      sessionId: new ObjectId(String(payload.sid)),
    };
  } catch {
    throw Errors.unauthorized('Your session has expired', 'TOKEN_EXPIRED');
  }
}

const hashToken = (token: string) => createHash('sha256').update(token).digest('hex');
const newRefreshToken = () => randomBytes(32).toString('base64url');
const refreshExpiry = () => new Date(Date.now() + config.refreshTokenTtlDays * 86_400_000);

export interface IssuedTokens {
  accessToken: string;
  refreshToken: string;
  /** Seconds until the access token expires. */
  expiresIn: number;
}

export async function startSession(user: UserDoc, client: string, device?: string): Promise<IssuedTokens> {
  const refreshToken = newRefreshToken();
  const now = new Date();
  const session: SessionDoc = {
    _id: new ObjectId(),
    userId: user._id,
    tokenHash: hashToken(refreshToken),
    client,
    device,
    createdAt: now,
    lastUsedAt: now,
    expiresAt: refreshExpiry(),
  };
  await cols.sessions.insertOne(session);
  return {
    accessToken: await signAccessToken(user, session._id),
    refreshToken,
    expiresIn: config.accessTokenTtlSeconds,
  };
}

/**
 * Exchanges a refresh token for a new pair. The old token stays usable for a
 * short grace period, so a reply lost on a bad connection does not sign the
 * device out.
 */
export async function refreshSession(refreshToken: string): Promise<{ tokens: IssuedTokens; user: UserDoc }> {
  const hash = hashToken(refreshToken);
  const session = await cols.sessions.findOne({ $or: [{ tokenHash: hash }, { prevTokenHash: hash }] });
  const now = new Date();
  if (!session || session.expiresAt < now) throw Errors.unauthorized();

  const usedPrevious = session.tokenHash !== hash;
  if (usedPrevious) {
    const age = session.rotatedAt ? now.getTime() - session.rotatedAt.getTime() : Infinity;
    if (age > config.refreshGraceSeconds * 1000) {
      // An old token long after rotation: treat the session as compromised.
      await cols.sessions.deleteOne({ _id: session._id });
      throw Errors.unauthorized();
    }
  }

  const user = await cols.users.findOne({ _id: session.userId });
  if (!user || !user.active) {
    await cols.sessions.deleteMany({ userId: session.userId });
    throw Errors.unauthorized('This account is switched off', 'ACCOUNT_DISABLED');
  }

  const next = newRefreshToken();
  await cols.sessions.updateOne(
    { _id: session._id },
    {
      $set: {
        tokenHash: hashToken(next),
        prevTokenHash: usedPrevious ? session.prevTokenHash : session.tokenHash,
        rotatedAt: usedPrevious ? session.rotatedAt : now,
        lastUsedAt: now,
        expiresAt: refreshExpiry(),
      },
    },
  );
  return {
    user,
    tokens: {
      accessToken: await signAccessToken(user, session._id),
      refreshToken: next,
      expiresIn: config.accessTokenTtlSeconds,
    },
  };
}

export async function endSession(sessionId: ObjectId): Promise<void> {
  await cols.sessions.deleteOne({ _id: sessionId });
}

export async function endAllSessions(userId: ObjectId): Promise<void> {
  await cols.sessions.deleteMany({ userId });
}
