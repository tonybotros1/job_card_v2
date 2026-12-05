import { z } from 'zod';

/**
 * Settings come from the environment (see .env.example). The process refuses
 * to start with anything missing or malformed.
 */
const schema = z.object({
  NODE_ENV: z.enum(['development', 'production', 'test']).default('development'),
  PORT: z.coerce.number().int().positive().default(8080),
  PUBLIC_URL: z.url(),
  FILES_PUBLIC_URL: z.url(),
  FILES_DIR: z.string().min(1),
  MONGODB_URI: z.string().min(1),
  // The cluster is shared with other applications: only ever open our own database.
  MONGODB_DB: z.string().regex(/^jobcard(_[a-z0-9]+)*$/, 'database name must start with "jobcard"'),
  JWT_SECRET: z.string().min(32),
  // Key file of the service account that sends push notifications. Without it push is off.
  FCM_SERVICE_ACCOUNT_FILE: z.string().optional(),
  // Until the switch: key file of the read-only account for the old app's database,
  // and the list of photo files that existed when the data was first moved.
  LEGACY_READER_FILE: z.string().optional(),
  LEGACY_PHOTO_LIST: z.string().optional(),
});

const parsed = schema.safeParse(process.env);
if (!parsed.success) {
  const problems = parsed.error.issues.map((i) => `${i.path.join('.')}: ${i.message}`).join('; ');
  throw new Error(`Invalid configuration – ${problems}`);
}

const env = parsed.data;

export const config = {
  env: env.NODE_ENV,
  isProduction: env.NODE_ENV === 'production',
  port: env.PORT,
  publicUrl: env.PUBLIC_URL.replace(/\/+$/, ''),
  filesPublicUrl: env.FILES_PUBLIC_URL.replace(/\/+$/, ''),
  filesDir: env.FILES_DIR,
  mongoUri: env.MONGODB_URI,
  mongoDb: env.MONGODB_DB,
  jwtSecret: new TextEncoder().encode(env.JWT_SECRET),
  fcmServiceAccountFile: env.FCM_SERVICE_ACCOUNT_FILE || undefined,
  legacyReaderFile: env.LEGACY_READER_FILE || undefined,
  legacyPhotoList: env.LEGACY_PHOTO_LIST || undefined,

  /** Access tokens are short; the refresh token keeps a device signed in. */
  accessTokenTtlSeconds: 15 * 60,
  refreshTokenTtlDays: 90,
  /** A rotated refresh token stays valid this long, for a reply lost on a bad connection. */
  refreshGraceSeconds: 5 * 60,

  cardsPageSize: 48,
  maxPhotoBytes: 25 * 1024 * 1024,
  maxVideoBytes: 150 * 1024 * 1024,
} as const;
