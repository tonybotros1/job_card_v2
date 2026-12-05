import { readFile } from 'node:fs/promises';

import { importPKCS8, SignJWT } from 'jose';

/** The key file of a Google service account (only the parts used here). */
export interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

const accounts = new Map<string, Promise<ServiceAccount | null>>();
const tokens = new Map<string, { token: string; expiresAt: number }>();

/**
 * Reads a service-account key file once. Without a file, or when it cannot be
 * read, the answer is null and the feature that needs it stays off.
 */
export function loadServiceAccount(file: string | undefined, feature: string): Promise<ServiceAccount | null> {
  if (!file) return Promise.resolve(null);
  let account = accounts.get(file);
  if (!account) {
    account = (async () => {
      try {
        return JSON.parse(await readFile(file, 'utf8')) as ServiceAccount;
      } catch (error) {
        console.warn(`${feature} is off: cannot read ${file} (${(error as Error).message})`);
        return null;
      }
    })();
    accounts.set(file, account);
  }
  return account;
}

/** A Google access token for one kind of use, renewed a few minutes before it runs out. */
export async function googleAccessToken(account: ServiceAccount, scope: string): Promise<string> {
  const cacheKey = `${account.client_email} ${scope}`;
  const cached = tokens.get(cacheKey);
  if (cached && Date.now() < cached.expiresAt) return cached.token;

  const assertion = await new SignJWT({ scope })
    .setProtectedHeader({ alg: 'RS256' })
    .setIssuer(account.client_email)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt()
    .setExpirationTime('1h')
    .sign(await importPKCS8(account.private_key, 'RS256'));
  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
    signal: AbortSignal.timeout(15_000),
  });
  if (!response.ok) throw new Error(`Google sign-in answered ${response.status}`);
  const json = (await response.json()) as { access_token: string; expires_in: number };
  tokens.set(cacheKey, { token: json.access_token, expiresAt: Date.now() + (json.expires_in - 300) * 1000 });
  return json.access_token;
}
