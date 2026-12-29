import {
  type Food,
  type Nutrients,
  validFood,
  validBarcode,
  nutrientIds,
  macroScore,
} from './nutrition';
import { apiOrigin, previewMode } from './records-target';

type Row = {
  code: string;
  name: string;
  unit: 'g' | 'ml';
  basis: number;
  kcal: number;
  portion?: number;
  source_date?: string;
  manufacturer?: string;
  nutrients: Nutrients;
  groups: number;
  stores: number;
  search_name: string;
  search_alias?: string;
};
type Match = { items: Food[]; more: boolean; local: boolean; total?: number };
const searchPageSize = 30;
const maxCatalogResponseBytes = 2_000_000;
const norm = (s: string) => s.toLowerCase().replace(/[\s_\u200b-\u200d]+/g, '');
export function matchSaved(foods: Food[], query: string) {
  const term = norm(query);
  const digits = query.replace(/[\s-]/g, '');
  const gtin = validBarcode(digits) ? digits.padStart(14, '0') : undefined;
  const seen = new Set<string>();
  return foods.filter((food) => {
    if (seen.has(food.id)) return false;
    const matched = gtin
      ? food.barcode?.padStart(14, '0') === gtin
      : [food.name, food.manufacturer, food.barcode].some((part) => part && norm(part).includes(term));
    if (term && !matched) return false;
    seen.add(food.id);
    return true;
  });
}
function validate(food: Food) {
  if (!validFood(food, food.portion ?? food.basis)) throw Error('Invalid food');
  for (const id of nutrientIds) {
    const estimate = food.nutrients._e?.[id];
    if (
      estimate &&
      (!Array.isArray(estimate) ||
        estimate.length < 3 ||
        !estimate.slice(0, 3).every((n) => typeof n === 'number' && Number.isFinite(n) && n >= 0))
    )
      throw Error('Invalid estimate');
  }
  for (const range of Object.values(food.nutrients._r ?? {})) {
    if (!Array.isArray(range) || range.length < 2 || !range.every((n) => Number.isFinite(n) && n > 0))
      throw Error('Invalid range');
  }
  return food;
}
function reference(row: Row): Food {
  if (
    !row.code ||
    typeof row.code !== 'string' ||
    typeof row.name !== 'string' ||
    !row.nutrients ||
    typeof row.nutrients !== 'object' ||
    Array.isArray(row.nutrients)
  )
    throw Error('Invalid catalog');
  return validate({
    id: 'mfds:' + row.code,
    name: row.name,
    source: '식약처 식품영양성분DB',
    unit: row.unit,
    basis: row.basis,
    kcal: row.kcal,
    portion: row.portion ?? undefined,
    nutrients: row.nutrients,
    sourceDate: typeof row.source_date === 'string' ? row.source_date : undefined,
    manufacturer: typeof row.manufacturer === 'string' ? row.manufacturer : undefined,
  });
}
async function limited(stream: ReadableStream<Uint8Array> | null, max: number) {
  if (!stream) throw Error('Empty response');
  const reader = stream.getReader(),
    decoder = new TextDecoder('utf-8', { fatal: true });
  let output = '',
    count = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    count += value.byteLength;
    if (count > max) {
      await reader.cancel();
      throw Error('Oversized catalog response');
    }
    output += decoder.decode(value, { stream: true });
  }
  return JSON.parse(output + decoder.decode());
}
async function api(path: string, workerPath: string, signal: AbortSignal, limit: number) {
  if (previewMode) throw Error('Catalog unavailable in preview');
  let url = apiOrigin + workerPath;
  let headers: HeadersInit | undefined;
  if (!apiOrigin) {
    const config = await fetch('/generated/food-api.json', { signal });
    if (!config.ok) throw Error('No configuration');
    const { origin, key } = await config.json();
    if (!/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(origin) ||
        typeof key !== 'string' || !key.startsWith('sb_publishable_'))
      throw Error('Invalid catalog configuration');
    url = origin + path;
    headers = { apikey: key };
  }
  const result = await fetch(url, {
    headers,
    signal,
    credentials: 'omit',
    referrerPolicy: 'no-referrer',
    ...(apiOrigin && { redirect: 'error' }),
  });
  if (!result.ok) throw Error('Catalog unavailable');
  return limited(result.body, Math.min(maxCatalogResponseBytes, limit));
}
let seed: Promise<Row[]> | undefined;
function localFoods(): Promise<Row[]> {
  if (!seed)
    seed = fetch('/generated/foods.gz')
      .then(async (r) => {
        if (!r.ok || !r.body) throw Error('No local catalog');
        const rows = await limited(r.body.pipeThrough(new DecompressionStream('gzip')), 40000000);
        if (!Array.isArray(rows)) throw Error('Invalid catalog');
        return rows as Row[];
      })
      .catch((err) => {
        seed = undefined;
        throw err;
      });
  return seed;
}

// Mirror the Android catalog's SQL ordering, keeping seed row order for ties.
function localRank(row: Row, term: string) {
  const exact = row.search_name === term;
  const alias = row.search_alias === term;
  const natural = (row.groups & 1) !== 0 && !(row.groups & 4);
  const raw = row.name.includes('_' + term + '_생것') || row.name === term + '_생것';
  const match = natural && (exact || alias || raw) ? 0 : exact ? 1 : alias ? 2 :
    row.search_name.startsWith(term) ? 3 : 4;
  const grams = exact && !(row.groups & 4) && row.manufacturer == null && row.unit === 'g';
  return 2 * match + (grams ? 0 : 1);
}

export async function searchFood(
  query: string,
  group: number,
  store: number,
  page: number,
  signal: AbortSignal,
  localOnly = false,
): Promise<Match> {
  const term = norm(query),
    offset = page * searchPageSize;
  if (!previewMode && !localOnly && (term || group)) {
    try {
      const params = new URLSearchParams({
        term,
        group_mask: String(group),
        store_mask: String(store),
        page_offset: String(offset),
      });
      const rows = await api(
        '/rest/v1/rpc/search_mfds?' + params,
        '/v1/foods/catalog?' + params,
        AbortSignal.any([signal, AbortSignal.timeout(4000)]),
        maxCatalogResponseBytes,
      );
      if (!Array.isArray(rows) || rows.length > searchPageSize + 1) throw Error('Invalid results');
      const items = await Promise.all(
        rows.slice(0, searchPageSize).map(async ({ item }) => {
          const raw = Uint8Array.from(atob(item.nutrients_z), (ch) => ch.charCodeAt(0));
          const stream = new Blob([raw]).stream().pipeThrough(new DecompressionStream('deflate'));
          return reference({ ...item, nutrients: await limited(stream, 65536) });
        }),
      );
      if (items.length || page > 0)
        return { items, more: rows.length > searchPageSize, local: false, total: rows[0]?.total };
    } catch (err) {
      if (signal.aborted) throw err;
    }
  }
  const rows = (await localFoods()).filter(
    (row) =>
      (!group || (row.groups & group) !== 0) &&
      (!store || (row.stores & store) !== 0) &&
      (!term || row.search_name.includes(term) || row.search_alias?.includes(term)),
  );
  if (term)
    rows.sort(
      (a, b) =>
        localRank(a, term) - localRank(b, term) || a.search_name.length - b.search_name.length,
    );
  return {
    items: rows.slice(offset, offset + searchPageSize).map(reference),
    more: offset + searchPageSize < rows.length,
    local: true,
    total: rows.length,
  };
}
export async function similarFoods(n: Nutrients): Promise<Food[]> {
  const candidates = (await localFoods())
    .map(reference)
    .map((food) => ({ food, score: macroScore(n, food) }))
    .filter((row) => Number.isFinite(row.score))
    .sort((a, b) => a.score - b.score);
  const distinct = new Map<string, Food>();
  for (const { food } of candidates) {
    if (!distinct.has(norm(food.name))) distinct.set(norm(food.name), food);
    if (distinct.size === 6) break;
  }
  return [...distinct.values()];
}
export type ProductHint = {
  name: string;
  manufacturer: string;
  category: string;
  retired: boolean;
  reference?: {
    year: number;
    match: 'report' | 'name';
    unit: 'g' | 'ml';
    basis: number;
    kcal: number;
    nutrients: { c: number; p: number; f: number };
  };
};
function readHint(row: (ProductHint & { code: string }) | undefined, code: string) {
  if (!row || row.code !== code || typeof row.name !== 'string' || !row.name.trim() ||
      typeof row.manufacturer !== 'string' || typeof row.category !== 'string' ||
      typeof row.retired !== 'boolean') return;
  const { name, manufacturer, category, retired, reference: r } = row;
  const hint: ProductHint = { name, manufacturer, category, retired };
  if (manufacturer.trim() && r && Number.isInteger(r.year) && r.year >= 2021 && r.year <= 2026 &&
      ['name', 'report'].includes(r.match) && ['g', 'ml'].includes(r.unit) &&
      r.basis > 0 && r.basis <= 10000 && r.kcal <= 9.2 * r.basis &&
      [r.basis, r.kcal, r.nutrients?.c, r.nutrients?.p, r.nutrients?.f].every(
        v => Number.isFinite(v) && v >= 0
      )) {
    const { c, p, f } = r.nutrients;
    hint.reference = { ...r, nutrients: { c, p, f } };
  }
  return hint;
}
export class ProductIssue extends Error {
  constructor(message: string, readonly hint?: ProductHint, readonly candidates: ProductHint[] = []) {
    super(message);
  }
}
export async function remoteProduct(
  code: string,
  method: 'manual' | 'scan' = 'manual',
): Promise<Food | undefined> {
  if (!validBarcode(code)) throw Error('Invalid product number');
  const params = new URLSearchParams({ code, platform: 'web', input_method: method });
  const { item, status, hint, reason, candidates } = await api(
    '/functions/v1/products?' + params,
    '/v1/products?' + params,
    AbortSignal.timeout(13000),
    64000,
  );
  if (item === null) {
    if (status === 'ambiguous') {
      if (reason === 'name_mismatch')
        throw new ProductIssue('바코드와 영양정보의 제품명이 달라요. 포장에 적힌 영양표를 입력해 주세요.');
      if (reason === 'multiple' && Array.isArray(candidates) &&
          candidates.length >= 2 && candidates.length <= 8) {
        const choices = candidates.map(row => readHint(row, code));
        if (choices.every((h): h is ProductHint =>
          !!h?.manufacturer.trim() && !h.retired && h.reference?.match === 'report'
        )) throw new ProductIssue('포장과 일치하는 제품과 제조사를 선택해 주세요.', undefined, choices);
      }
      throw new ProductIssue('바코드만으로 제품을 특정하기 어려워요. 영양표를 확인해 주세요.');
    }
    if (status === 'incomplete') {
      const label = readHint(hint, code);
      throw new ProductIssue(
        reason === 'name_mismatch' && label?.reference
          ? '제품명 표기가 달라요. 제조사와 품목보고번호가 일치하는 참고값을 포장과 비교해 주세요.'
          : label?.reference
          ? '참고용 영양정보예요. 제품과 영양표가 모두 일치하는지 확인해 주세요.'
          : '제품의 영양정보가 부족해요. 영양표를 직접 입력해 주세요.',
        label,
      );
    }
    if (status === 'not_found') return undefined;
    throw Error('Invalid lookup status');
  }
  if (
    (status !== undefined && status !== 'found') ||
    typeof item.code !== 'string' ||
    !validBarcode(item.code) ||
    item.code.padStart(14, '0') !== code.padStart(14, '0') ||
    !['off', 'usda', 'mfds'].includes(item.source) ||
    typeof item.name !== 'string'
  )
    throw Error('Invalid product');
  const domestic = item.source === 'mfds';
  if (!['g', 'ml'].includes(item.unit) || !item.nutrients ||
      typeof item.nutrients !== 'object' || Array.isArray(item.nutrients))
    throw Error('Invalid product unit or nutrients');
  return validate({
    id: 'barcode:' + code.padStart(14, '0'),
    barcode: code,
    name: item.name,
    unit: item.unit,
    basis: domestic ? item.basis : 100,
    kcal: item.kcal,
    nutrients: item.nutrients,
    manufacturer: domestic && typeof item.manufacturer === 'string' ? item.manufacturer : undefined,
    sourceDate: domestic && typeof item.sourceDate === 'string' ? item.sourceDate : undefined,
    source: domestic
      ? '식약처 식품영양성분DB · C005 바코드'
      : item.source === 'off'
        ? 'Open Food Facts · ODbL'
        : 'USDA FoodData Central',
  });
}
