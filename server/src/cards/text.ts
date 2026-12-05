import type { CardDoc } from '../domain.js';

/** Collapses whitespace and control characters typed or pasted into a field. */
export function clean(value: unknown): string {
  return String(value ?? '')
    .replace(/[\s\p{Cc}\p{Cf}]+/gu, ' ')
    .trim();
}

/** Plate or chassis number reduced to upper-case letters and digits. */
export function alnumKey(value: string): string {
  return value.toUpperCase().replace(/[^A-Z0-9]/g, '');
}

/** Chassis numbers shorter than this are too vague to link visits by. */
const MIN_VIN_KEY = 6;
/** Plates like "0" or "1" are placeholders staff type when there is no plate. */
const MIN_PLATE_KEY = 3;

export function plateKeyOf(plate: string): string {
  const key = alnumKey(plate);
  return key.length >= MIN_PLATE_KEY ? key : '';
}

export function vinKeyOf(chassis: string): string {
  const key = alnumKey(chassis);
  return key.length >= MIN_VIN_KEY ? key : '';
}

type Searchable = Pick<
  CardDoc,
  'customerName' | 'brand' | 'model' | 'plate' | 'receivedOn' | 'chassis' | 'phone'
> &
  Partial<Pick<CardDoc, 'trim' | 'year'>>;

/** The text the search box matches against, lower-case. */
export function searchTextOf(card: Searchable): string {
  return [card.customerName, card.brand, card.model, card.trim ?? '', card.year ?? '', card.plate, card.receivedOn, card.chassis, card.phone]
    .map((part) => clean(part).toLowerCase())
    .filter(Boolean)
    .join(' ');
}

const escapeRegex = (text: string) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** Every word of the query must appear somewhere in the card's search text. */
export function searchFilter(query: string): { search: { $regex: string } }[] {
  return clean(query)
    .toLowerCase()
    .split(' ')
    .filter(Boolean)
    .slice(0, 8)
    .map((word) => ({ search: { $regex: escapeRegex(word) } }));
}

/** The derived fields that must follow the typed ones. */
export function derivedFields(card: Searchable): Pick<CardDoc, 'search' | 'plateKey' | 'vinKey'> {
  return {
    search: searchTextOf(card),
    plateKey: plateKeyOf(card.plate),
    vinKey: vinKeyOf(card.chassis),
  };
}
