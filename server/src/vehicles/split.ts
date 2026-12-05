import { CATALOGUE } from './catalogue.js';

/** A vehicle the way cards store it since the four-field form. */
export interface Vehicle {
  brand: string;
  model: string;
  trim: string;
  year: string;
}

/**
 * Cards used to hold the brand and model together in one field ("GMC Sierra
 * Denali") and the year in the other ("2018"). This turns such a pair into
 * brand / model / trim / year, using the catalogue to find where one ends and
 * the next begins. Text it does not recognise is kept exactly as typed, in the
 * most specific field it can be sure of, so nothing staff wrote is lost.
 */

/** Letters and digits only, lower-case: "F-150" = "f 150" = "F150". */
const keyOf = (text: string) => text.toLowerCase().replace(/[^a-z0-9]/g, '');
const tidy = (text: string) => text.replace(/\s+/g, ' ').replace(/^[\s/.,;:-]+|[\s/.,;:-]+$/g, '').trim();

/** How staff wrote a brand -> the catalogue's spelling. */
const BRAND_ALIASES: Record<string, string> = {
  chevroleet: 'Chevrolet',
  chevtolet: 'Chevrolet',
  chevy: 'Chevrolet',
  bently: 'Bentley',
  lincolin: 'Lincoln',
  porche: 'Porsche',
  mecedes: 'Mercedes',
  mersedes: 'Mercedes',
  mercedesbenz: 'Mercedes',
  hunda: 'Honda',
  valvo: 'Volvo',
  bme: 'BMW',
  volkswagen: 'VW',
  rangrover: 'Range Rover',
  rangerrover: 'Range Rover',
  jagwar: 'Jaguar',
  getour: 'Jetour',
  getoyr: 'Jetour',
};

/** Misspelt or shortened models, per brand -> the catalogue's model (and trim). */
const MODEL_ALIASES: Record<string, Record<string, string | [string, string]>> = {
  Chevrolet: { taho: 'Tahoe', cruzeiro: 'Cruze' },
  Ford: { raptor: ['F-150', 'Raptor'], fista: 'Fiesta' },
  GMC: { sieera: 'Sierra', sierea: 'Sierra', suerra: 'Sierra', terrin: 'Terrain' },
  Hyundai: { elentra: 'Elantra', eracruz: 'Veracruz' },
  Jeep: { cherookee: 'Cherokee' },
  Kia: { sportag: 'Sportage', optoma: 'Optima', fote: 'Forte' },
  Lamborghini: { glardo: 'Gallardo' },
  'Land Rover': { definder: 'Defender', difinder: 'Defender', ls4: 'LR4' },
  Mercedes: { gt: 'AMG GT' },
  Mitsubishi: { aultlander: 'Outlander', montrosesport: 'Montero Sport' },
  Nissan: { suuny: 'Sunny', patrolsaf: 'Patrol Safari' },
  Porsche: {
    boxter: 'Boxster',
    boxer: 'Boxster',
    '718booster': '718 Boxster',
    cayman718: '718 Cayman',
    cayan: 'Cayenne',
    caynne: 'Cayenne',
  },
  Toyota: {
    landcruiserprado: 'Prado',
    pardo: 'Prado',
    ruch: 'Rush',
    hilyux: 'Hilux',
    sequia: 'Sequoia',
    tandra: 'Tundra',
  },
};

const TRIM_FIXES: Record<string, string> = { denale: 'Denali' };

interface ModelEntry {
  name: string;
  /** Trim key -> the catalogue's spelling ("63" and "63amg" both give "63 AMG"). */
  trims: Map<string, string>;
  /**
   * The trims that may name the model on their own ("G 63" -> G-Class). A bare
   * number-and-letter left over from a longer name ("45 S") is not enough.
   */
  telling: Map<string, string>;
}
interface BrandEntry {
  name: string;
  /** Model key (or alias) -> the model, with a trim when the alias implies one. */
  models: Map<string, { model: ModelEntry; trim?: string }>;
  list: ModelEntry[];
}

const brands = new Map<string, BrandEntry>();
/** Model key -> the brands that have such a model, for text with no brand in it. */
const brandsOfModel = new Map<string, BrandEntry[]>();

for (const [brandName, modelList] of Object.entries(CATALOGUE)) {
  const entry: BrandEntry = { name: brandName, models: new Map(), list: [] };
  for (const [modelName, trimList] of Object.entries(modelList)) {
    const model: ModelEntry = { name: modelName, trims: new Map(), telling: new Map() };
    for (const trimName of trimList) {
      const key = keyOf(trimName);
      model.trims.set(key, trimName);
      model.telling.set(key, trimName);
      if (key.endsWith('amg') && key.length > 3) {
        model.trims.set(key.slice(0, -3), trimName);
        if (/^[a-z]/i.test(trimName)) model.telling.set(key.slice(0, -3), trimName);
      }
    }
    entry.models.set(keyOf(modelName), { model });
    entry.list.push(model);
    brandsOfModel.set(keyOf(modelName), [...(brandsOfModel.get(keyOf(modelName)) ?? []), entry]);
  }
  for (const [alias, target] of Object.entries(MODEL_ALIASES[brandName] ?? {})) {
    const [modelName, trim] = typeof target === 'string' ? [target, undefined] : target;
    const model = entry.list.find((m) => m.name === modelName);
    if (model) entry.models.set(alias, { model, trim });
  }
  brands.set(keyOf(brandName), entry);
}
for (const [alias, brandName] of Object.entries(BRAND_ALIASES)) {
  const entry = brands.get(keyOf(brandName));
  if (entry) brands.set(alias, entry);
}

interface Cut<T> {
  value: T;
  /** What follows the match, as typed. */
  rest: string;
  /** The match ended between two words (not in the middle of one). */
  clean: boolean;
}

/**
 * Finds the longest key of `candidates` that the text starts with, comparing
 * letters and digits only, and returns what is left of the text after it.
 */
function cutPrefix<T>(text: string, candidates: Map<string, T>): Cut<T>[] {
  const found: Cut<T>[] = [];
  let key = '';
  for (let i = 0; i < text.length; i += 1) {
    const char = text[i]!.toLowerCase();
    if (!/[a-z0-9]/.test(char)) continue;
    key += char;
    const value = candidates.get(key);
    if (value === undefined) continue;
    const next = text[i + 1];
    found.push({ value, rest: text.slice(i + 1), clean: next === undefined || !/[a-z0-9]/i.test(next) });
  }
  return found.reverse(); // longest first
}

/** The trim as the catalogue spells it, or as typed when it is not listed. */
function trimOf(model: ModelEntry, typed: string): string {
  const text = tidy(typed);
  return model.trims.get(keyOf(text)) ?? TRIM_FIXES[keyOf(text)] ?? text;
}

function modelAndTrim(brand: BrandEntry, typed: string): { model: string; trim: string } {
  const text = tidy(typed);
  if (!text) return { model: '', trim: '' };
  const cuts = cutPrefix(text, brand.models);

  // "Sierra Denali", "X-Trail SV": a model, then perhaps a trim.
  const whole = cuts.find((cut) => cut.clean);
  // "Q50S", "ES350", "Sentra1.8": written together, accepted when the rest is a known trim.
  const joined = cuts.find((cut) => !cut.clean && cut.value.model.trims.has(keyOf(cut.rest)));
  const cut = whole && joined ? (whole.rest.length <= joined.rest.length ? whole : joined) : (whole ?? joined);
  if (cut) {
    const { model, trim } = cut.value;
    const rest = trimOf(model, cut.rest);
    return { model: model.name, trim: [trim, rest].filter(Boolean).join(' ') };
  }

  // "C 200", "320i", "Carrera S": only the trim was written, and one model has it.
  // (The longest match decides: "S 500" is the S-Class's "S 500", not an AMG GT "S".)
  const candidates = brand.list
    .map((model) => ({ model, cut: cutPrefix(text, model.telling).find((c) => c.clean) }))
    .filter((candidate) => candidate.cut !== undefined)
    .sort((a, b) => a.cut!.rest.length - b.cut!.rest.length);
  const best = candidates[0];
  if (best && candidates.filter((c) => c.cut!.rest.length === best.cut!.rest.length).length === 1) {
    return { model: best.model.name, trim: [best.cut!.value, tidy(best.cut!.rest)].filter(Boolean).join(' ') };
  }
  return { model: text, trim: '' };
}

/** The year the old "model" field held: 2018 -> "2018"; "0", "o", "" -> unknown. */
function yearOf(oldModel: string): string {
  const text = tidy(oldModel);
  return /^[0o]*$/i.test(text) ? '' : text;
}

export function splitLegacyVehicle(oldBrand: string, oldModel: string): Vehicle {
  let text = tidy(oldBrand);
  let year = yearOf(oldModel);
  // Now and then the "model" field held a word instead of the year ("Safari"):
  // that belongs to the vehicle's name, unless the name already says it.
  if (/[a-z]/i.test(year)) {
    if (!keyOf(text).includes(keyOf(year))) text = tidy(`${text} ${year}`);
    year = '';
  }
  if (!text) return { brand: '', model: '', trim: '', year };

  // The brand comes first. Written together with the model ("Mazda3", "MG5") it
  // counts when the brand is long enough to be no accident or a model follows.
  for (const cut of cutPrefix(text, brands)) {
    const follows = tidy(cut.rest);
    const modelFollows = cutPrefix(follows, cut.value.models).some((c) => c.clean);
    if (cut.clean || keyOf(cut.value.name).length >= 4 || modelFollows) {
      return { brand: cut.value.name, ...modelAndTrim(cut.value, follows), year };
    }
  }

  // "Duster Renault": the brand at the end.
  const words = text.split(' ');
  const last = brands.get(keyOf(words[words.length - 1]!));
  if (words.length > 1 && last) return { brand: last.name, ...modelAndTrim(last, words.slice(0, -1).join(' ')), year };

  // "Patrol", "Land Cruiser": no brand, but only one brand has such a model.
  for (const cut of cutPrefix(text, brandsOfModel)) {
    if (cut.clean && cut.value.length === 1) return { brand: cut.value[0]!.name, ...modelAndTrim(cut.value[0]!, text), year };
  }
  return { brand: text, model: '', trim: '', year };
}

/** "GMC Sierra Denali 2018": what lists, banners and notifications show. */
export function vehicleTitle(vehicle: Partial<Vehicle>): string {
  return [vehicle.brand, vehicle.model, vehicle.trim, vehicle.year]
    .map((part) => (part ?? '').trim())
    .filter(Boolean)
    .join(' ');
}
