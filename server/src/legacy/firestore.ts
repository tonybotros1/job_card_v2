import { googleAccessToken, type ServiceAccount } from '../google/auth.js';
import type { LegacyCard } from './map.js';

/**
 * Read-only access to the old app's database (Firestore), for copying its
 * cards over until the switch. The service account behind it may only read.
 */
const SCOPE = 'https://www.googleapis.com/auth/datastore';

type FirestoreValue = Record<string, unknown>;
interface FirestoreDocument {
  name: string;
  fields?: Record<string, FirestoreValue>;
}

/** A Firestore value as plain JSON (timestamps become ISO strings). */
function plain(value: FirestoreValue): unknown {
  if ('stringValue' in value) return value.stringValue;
  if ('booleanValue' in value) return value.booleanValue;
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return value.doubleValue;
  if ('timestampValue' in value) return value.timestampValue;
  if ('arrayValue' in value) return ((value.arrayValue as { values?: FirestoreValue[] }).values ?? []).map(plain);
  if ('mapValue' in value) return fieldsOf((value.mapValue as { fields?: Record<string, FirestoreValue> }).fields ?? {});
  return null;
}
const fieldsOf = (map: Record<string, FirestoreValue>) => Object.fromEntries(Object.entries(map).map(([key, value]) => [key, plain(value)]));
const cardOf = (document: FirestoreDocument): LegacyCard => ({ id: document.name.split('/').pop()!, ...fieldsOf(document.fields ?? {}) }) as LegacyCard;

export interface OldBranch {
  name: string;
  legacyUserId: string;
}

export class OldDatabase {
  private readonly root: string;

  /** How many documents were read, to keep an eye on the old project's daily allowance. */
  reads = 0;

  constructor(private readonly account: ServiceAccount) {
    this.root = `https://firestore.googleapis.com/v1/projects/${account.project_id}/databases/(default)/documents`;
  }

  private async call(pathname: string, body?: unknown): Promise<unknown> {
    const response = await fetch(this.root + pathname, {
      method: body ? 'POST' : 'GET',
      headers: {
        authorization: `Bearer ${await googleAccessToken(this.account, SCOPE)}`,
        ...(body ? { 'content-type': 'application/json' } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(60_000),
    });
    if (response.status === 404) return null;
    if (!response.ok) throw new Error(`The old database answered ${response.status}: ${(await response.text()).slice(0, 200)}`);
    return response.json();
  }

  /** The two branch accounts of the old app. */
  async branches(): Promise<OldBranch[]> {
    const page = (await this.call('/users?pageSize=100')) as { documents?: FirestoreDocument[] } | null;
    const documents = page?.documents ?? [];
    this.reads += Math.max(documents.length, 1);
    return documents.map((document) => {
      const fields = fieldsOf(document.fields ?? {}) as { name?: string; user_id?: string };
      return { name: String(fields.name ?? ''), legacyUserId: String(fields.user_id ?? '') };
    });
  }

  /** Every card, page by page. Costs one read per card: once a night at most. */
  async allCards(): Promise<LegacyCard[]> {
    const cards: LegacyCard[] = [];
    let pageToken: string | undefined;
    do {
      const query = `pageSize=300${pageToken ? `&pageToken=${encodeURIComponent(pageToken)}` : ''}`;
      const page = (await this.call(`/car_card?${query}`)) as { documents?: FirestoreDocument[]; nextPageToken?: string } | null;
      if (!page) throw new Error('The old database has no cards collection');
      for (const document of page.documents ?? []) cards.push(cardOf(document));
      this.reads += page.documents?.length ?? 1;
      pageToken = page.nextPageToken;
    } while (pageToken);
    return cards;
  }

  /** The cards one field of which passes a test, e.g. created after a moment. */
  async cardsWhere(field: string, op: 'GREATER_THAN' | 'EQUAL', value: FirestoreValue): Promise<LegacyCard[]> {
    const rows = (await this.call(':runQuery', {
      structuredQuery: {
        from: [{ collectionId: 'car_card' }],
        where: { fieldFilter: { field: { fieldPath: field }, op, value } },
      },
    })) as { document?: FirestoreDocument }[] | null;
    const cards = (rows ?? []).filter((row) => row.document).map((row) => cardOf(row.document!));
    this.reads += Math.max(cards.length, 1);
    return cards;
  }

  /** One card by its id, or null when it was deleted. */
  async card(id: string): Promise<LegacyCard | null> {
    const document = (await this.call(`/car_card/${encodeURIComponent(id)}`)) as FirestoreDocument | null;
    this.reads += 1;
    return document ? cardOf(document) : null;
  }
}
