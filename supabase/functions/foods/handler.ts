import { categoryBands } from "./category_bands.ts";
import { isPublishableKey } from "../_shared/publishable_keys.ts";

// Public food references only. This function never queries workout/user tables.
const ENDPOINT = "https://apis.data.go.kr/1471000/FoodNtrCpntDbInfo03/getFoodNtrCpntDbInq03";
const MAX_RESULTS = 30;
const MAX_BYTES = 2_000_000;
const CACHE_MS = 10 * 60 * 1000;
const MAX_CACHE_ENTRIES = 200;

type JsonObject = Record<string, unknown>;
export type FoodReference = {
  id: string; name: string; basisQuantity: number; unit: string;
  basisCalories: number; source: string; manufacturer: string | null;
  sourceDate: string | null;
  nutrients?: Nutrients;
  servingQuantity: number | null; servingDescription: string | null;
  servingSource: "DISH_ONE_SERVING" | "NUTRI_AMOUNT_SERVING" | null;
};
type FoodPage = { items: FoodReference[]; nextPage: number | null };
type Options = {
  apiKey: () => string;
  previousCatalogKey?: string;
  publishableKeys: () => string[];
  requiresPublishableKey?: (request: Request) => boolean;
  fetcher?: typeof fetch;
  now?: () => number;
  timeoutMs?: number;
  requestsPerMinute?: number;
};

class UpstreamError extends Error {}
class RateLimitError extends Error {}
const object = (v: unknown): v is JsonObject => v !== null && typeof v === "object" && !Array.isArray(v);
const text = (v: unknown): string => typeof v === "string" ? v.trim() : "";
const withoutSeparators = (value: string): string => value.normalize("NFKC").replace(/[\s()·ㆍ‐‑–—-]+/gu, "");
const compactName = (value: string): string => withoutSeparators(value).toLowerCase();

// AMT_NUM15 is vitamin A in μg. Use AMT_NUM14 for the catalog's μg RAE.
const nutrientFields = {
  2: "w", 3: "p", 4: "f", 5: "as", 6: "c", 7: "su", 8: "fi",
  9: "ca", 10: "fe", 11: "ph", 12: "k", 13: "na", 14: "va",
  16: "re", 17: "bc", 18: "b1", 19: "b2", 20: "b3", 21: "vc",
  22: "vd", 23: "ch", 24: "sf", 25: "tf",
} as const;
const decimalAmount = /^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$/;

type NutrientCode = typeof nutrientFields[keyof typeof nutrientFields];
type Measured = Partial<Record<NutrientCode, number>>;
type Estimate = [median: number, low: number, high: number, count: number, source: string, confidence: "m" | "l"];
type Estimates = Partial<Record<NutrientCode, Estimate>>;
type Ranges = Partial<Record<"kcal" | "p" | "f" | "c", [number, number]>>;
type Nutrients = Measured & { _e?: Estimates; _r?: Ranges; _rs?: string };
type Band = Partial<Record<NutrientCode, [n: number, p10: number, p50: number, p90: number]>> & { _r?: Ranges };
type Variants = Partial<Record<"g" | "ml" | "*", Band | "*">>;
type Level = "rep" | "sub";
type Group = { source: string; variants: Variants };
type Unit = "g" | "ml";

const bands = categoryBands as Record<string, Record<Level, Record<string, Variants>>>;
const nutrientCodes = Object.values(nutrientFields);
const typeNames = new Map([["가공식품", "P"], ["음식", "D"], ["원재료성 식품", "R"]]);
const representativeNames = Object.entries(bands).flatMap(([type, levels]) =>
  Object.keys(levels.rep ?? {}).map((name) => ({ type, name, key: compactName(name) })))
  .filter(({ key }) => Array.from(key).length >= 2)
  .sort((a, b) => b.key.length - a.key.length || a.name.localeCompare(b.name, "ko"));

function nutrientAmounts(row: JsonObject): Measured {
  const amounts: Measured = {};
  for (const [field, code] of Object.entries(nutrientFields)) {
    const raw = row[`AMT_NUM${field}`];
    const value = typeof raw === "number" ? raw
      : typeof raw === "string" && decimalAmount.test(raw.trim()) ? Number(raw) : NaN;
    if (Number.isFinite(value) && value >= 0) amounts[code] = value;
  }
  return amounts;
}

function categoryName(value: unknown): string {
  const name = text(value);
  return name === "해당없음" ? "" : name;
}

function category(type: string, level: Level, name: string): Group | undefined {
  const names = Object.hasOwn(bands, type) ? bands[type][level] : undefined;
  if (!names || !Object.hasOwn(names, name)) return undefined;
  return { variants: names[name], source: `${level === "rep" ? "대표식품" : "소분류"}:${name}` };
}

function variant(group: Group | undefined, unit: Unit | "*"): Band | undefined {
  const selected = group?.variants[unit];
  const result = selected === "*" ? group?.variants["*"] : selected;
  return result === "*" ? undefined : result;
}

function addCategoryNutrients(row: JsonObject, code: string, name: string, unit: Unit, quantity: number): Nutrients {
  const result: Nutrients = nutrientAmounts(row);
  // Names and data type come from the FoodNtrCpntDbInq03 response schema.
  const repName = categoryName(row.FOOD_REF_NM);
  const subName = categoryName(row.FOOD_CAT3_NM);
  const declaredType = text(row.DB_GRP_CM);
  const prefix = /^[PDR]/.exec(code)?.[0];
  let dataType = (Object.hasOwn(bands, declaredType) ? declaredType : undefined)
    ?? typeNames.get(text(row.DB_GRP_NM)) ?? prefix;
  if (!dataType && (repName || subName)) {
    const exactTypes = Object.keys(bands).filter((type) =>
      category(type, "rep", repName) || category(type, "sub", subName));
    if (exactTypes.length === 1) dataType = exactTypes[0];
  }
  const rep = dataType ? category(dataType, "rep", repName) : undefined;
  const sub = dataType ? category(dataType, "sub", subName) : undefined;
  let inferred: Group | undefined;
  if (!repName || !subName) {
    const target = compactName(name);
    const matches = representativeNames.filter((candidate) =>
      (!dataType || candidate.type === dataType) && target.includes(candidate.key));
    const longest = matches[0];
    if (longest && longest.name !== repName &&
        !matches.some((candidate) => candidate.key === longest.key && candidate.type !== longest.type)) {
      inferred = category(longest.type, "rep", longest.name);
    }
  }

  // Try same-unit official categories before the pooled and name-based fallbacks.
  const candidates = ([unit, "*"] as const).flatMap((donorUnit) => [
    { group: rep, band: variant(rep, donorUnit), minimum: 10, medium: donorUnit === unit },
    { group: sub, band: variant(sub, donorUnit), minimum: 10, medium: false },
    { group: rep, band: variant(rep, donorUnit), minimum: 5, medium: false },
  ]);
  candidates.push(...([unit, "*"] as const).map((donorUnit) => ({
    group: inferred, band: variant(inferred, donorUnit), minimum: 5, medium: false,
  })));

  const estimates: Estimates = {};
  const factor = quantity / 100;
  for (const nutrient of nutrientCodes) {
    if (result[nutrient] !== undefined) continue;
    for (const { group, band, minimum, medium } of candidates) {
      const percentiles = band?.[nutrient];
      if (!group || !percentiles || percentiles[0] < minimum) continue;
      const [count, p10, p50, p90] = percentiles;
      const value = p50 * factor, low = p10 * factor, high = p90 * factor;
      if (!Number.isFinite(high)) continue;
      estimates[nutrient] = [value, low, high, count, group.source, medium ? "m" : "l"];
      break;
    }
  }
  if (Object.keys(estimates).length) result._e = estimates;
  const range = candidates.find(({ band }) => band?._r?.kcal);
  if (range?.group && range.band?._r) {
    result._r = range.band._r;
    result._rs = range.group.source;
  }
  return result;
}

// SERVING_SIZE is the nutrient denominator, NOT a portion. Z10500 is food
// weight (potentially a whole package), so it must never become one serving.
// The official schema does not specify a unit for bare numeric portion values;
// accept only an explicit g/ml amount matching the nutrient denominator.
function serving(row: JsonObject, unit: string, basisQuantity: number, basisCalories: number): Pick<FoodReference, "servingQuantity" | "servingDescription" | "servingSource"> {
  for (const field of ["DISH_ONE_SERVING", "NUTRI_AMOUNT_SERVING"] as const) {
    const description = text(row[field]);
    const value = description.normalize("NFKC");
    const amount = /^(\d+(?:\.\d+)?)\s*(g|ml)$/i.exec(value)
      ?? /^(?:\d+(?:\.\d+)?\s*[가-힣]+)\s*\(\s*(\d+(?:\.\d+)?)\s*(g|ml)\s*\)$/i.exec(value);
    if (!amount || amount[2].toLowerCase() !== unit) continue;
    const quantity = Number(amount[1]);
    const calories = basisCalories * (quantity / basisQuantity);
    if (Number.isFinite(quantity) && quantity > 0 && Number.isFinite(calories) && calories <= 2147483647) {
      return { servingQuantity: quantity, servingDescription: description, servingSource: field };
    }
  }
  return { servingQuantity: null, servingDescription: null, servingSource: null };
}

export function normalizeFood(row: JsonObject): FoodReference | null {
  const basis = /^(\d+(?:\.\d+)?)\s*(g|ml)$/i.exec(text(row.SERVING_SIZE));
  if (!basis || typeof row.AMT_NUM1 === "boolean" || row.AMT_NUM1 === null) return null;
  const energyText = typeof row.AMT_NUM1 === "number" ? String(row.AMT_NUM1) : text(row.AMT_NUM1);
  if (!energyText) return null;
  const quantity = Number(basis[1]), calories = Number(energyText);
  const code = text(row.FOOD_CD), name = text(row.FOOD_NM_KR);
  if (!code || !name || !Number.isFinite(quantity) || quantity <= 0 || !Number.isFinite(calories) || calories < 0) return null;
  const unit = basis[2].toLowerCase() as Unit;
  const nutrients = addCategoryNutrients(row, code, name, unit, quantity);
  return {
    id: `mfds:${code}`, name, basisQuantity: quantity, unit,
    basisCalories: calories, source: "식품의약품안전처 식품영양성분DB",
    manufacturer: text(row.MAKER_NM) || null,
    sourceDate: text(row.UPDATE_DATE) || text(row.RESEARCH_YMD) || null,
    ...(Object.keys(nutrients).length ? { nutrients } : {}),
    ...serving(row, unit, quantity, calories),
  };
}

export function parseFoods(payload: unknown): FoodReference[] {
  return parsePage(payload, 1).items;
}

function parsePage(payload: unknown, page: number): FoodPage {
  if (!object(payload)) throw new UpstreamError();
  const response = payload.response ?? payload;
  if (!object(response) || !object(response.header)) throw new UpstreamError();
  const code = String(response.header.resultCode ?? "");
  if (!["00", "0", "03"].includes(code)) throw new UpstreamError();
  if (code === "03") return { items: [], nextPage: null };
  const body = response.body;
  if (!object(body)) throw new UpstreamError();
  const rawCount = String(body.totalCount ?? "");
  const totalCount = /^\d+$/.test(rawCount) && Number.isSafeInteger(Number(rawCount)) ? Number(rawCount) : null;
  let items = body.items;
  if (object(items)) {
    items = items.item;
    if (object(items)) items = [items];
  }
  if (items === null || items === undefined || items === "" || (Array.isArray(items) && !items.length)) {
    if (totalCount !== null && (page - 1) * MAX_RESULTS >= totalCount) return { items: [], nextPage: null };
    throw new UpstreamError();
  }
  if (!Array.isArray(items) || items.some((row) => !object(row))) throw new UpstreamError();
  const results: FoodReference[] = [], seen = new Set<string>();
  for (const row of items.slice(0, MAX_RESULTS)) {
    const food = normalizeFood(row);
    if (food && !seen.has(food.id)) { seen.add(food.id); results.push(food); }
  }
  // Counts and page offsets belong to the raw upstream feed. A page with no
  // usable entries can still be followed by a page with selectable products.
  const hasMore = totalCount === null ? items.length >= MAX_RESULTS : page * MAX_RESULTS < totalCount;
  return { items: results, nextPage: hasMore ? page + 1 : null };
}

function rankItems(items: FoodReference[], query: string): FoodReference[] {
  const target = compactName(query);
  const score = (name: string): number => {
    const candidate = compactName(name);
    if (candidate === target) return 0;
    return candidate.startsWith(target) ? 1 : 2;
  };
  return items.map((item) => ({ item, score: score(item.name) }))
    .sort((a, b) => a.score - b.score).map(({ item }) => item);
}

function hasCandidates(page: FoodPage): boolean {
  return page.items.length > 0 || page.nextPage !== null;
}

function candidatePrefix(joined: string): string | null {
  const characters = Array.from(joined);
  if (characters.length < 3 || !/^[\p{L}\p{N}]+$/u.test(joined)) return null;
  // A shorter official name query recovers candidates when there is a space
  // within the complete product name. Compare the full name after fetching.
  const length = characters.length <= 3 ? 1 : characters.length <= 5 ? 2 : 3;
  return characters.slice(0, length).join("");
}

function matchingNames(items: FoodReference[], query: string): FoodReference[] {
  const target = compactName(query);
  return rankItems(items.filter((food) => compactName(food.name).includes(target)), query);
}

async function readBounded(response: Response): Promise<unknown> {
  if (!response.body) throw new UpstreamError();
  const reader = response.body.getReader(), chunks: Uint8Array[] = [];
  let length = 0;
  try {
    while (true) {
      const next = await reader.read();
      if (next.done) break;
      length += next.value.byteLength;
      if (length > MAX_BYTES) { await reader.cancel(); throw new UpstreamError(); }
      chunks.push(next.value);
    }
  } finally { reader.releaseLock(); }
  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
}

export function createFoodHandler(options: Options): (request: Request) => Promise<Response> {
  const fetcher = options.fetcher ?? fetch, now = options.now ?? Date.now;
  const cache = new Map<string, { expires: number; result: FoodPage }>();
  const pending = new Map<string, Promise<FoodPage>>();
  let windowStart = now(), outboundCount = 0;
  const headers = {
    "Content-Type": "application/json; charset=utf-8",
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Headers": "apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "GET, OPTIONS",
    "Cache-Control": "no-store",
  };
  const reply = (body: unknown, status = 200, extra: Record<string, string> = {}) =>
    new Response(JSON.stringify(body), { status, headers: { ...headers, ...extra } });

  async function load(query: string, page: number, key: string): Promise<FoodPage> {
    const url = new URL(ENDPOINT);
    let decoded = key;
    try { decoded = decodeURIComponent(key); } catch { throw new UpstreamError(); }
    url.search = new URLSearchParams({ serviceKey: decoded, type: "json", pageNo: String(page), numOfRows: String(MAX_RESULTS), FOOD_NM_KR: query }).toString();
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), options.timeoutMs ?? 8000);
    try {
      const response = await fetcher(url, { headers: { Accept: "application/json" }, signal: abort.signal, redirect: "error" });
      if (!response.ok) { await response.body?.cancel(); throw new UpstreamError(); }
      const result = parsePage(await readBounded(response), page);
      return { ...result, items: rankItems(result.items, query) };
    } finally { clearTimeout(timer); }
  }

  async function getPage(query: string, page: number, key: string) {
    const cacheKey = JSON.stringify([query, page]);
    const hit = cache.get(cacheKey);
    if (hit && hit.expires > now()) return { result: hit.result, cacheStatus: "hit" };
    if (hit) cache.delete(cacheKey);
    let task = pending.get(cacheKey);
    if (!task) {
      if (now() - windowStart >= 60_000) { windowStart = now(); outboundCount = 0; }
      if (outboundCount >= (options.requestsPerMinute ?? 30)) throw new RateLimitError();
      outboundCount++;
      task = load(query, page, key);
      pending.set(cacheKey, task);
    }
    try {
      const result = await task;
      if (!cache.has(cacheKey) && cache.size >= MAX_CACHE_ENTRIES) cache.delete(cache.keys().next().value!);
      cache.set(cacheKey, { expires: now() + CACHE_MS, result });
      return { result, cacheStatus: "miss" };
    } finally {
      if (pending.get(cacheKey) === task) pending.delete(cacheKey);
    }
  }

  async function search(query: string, page: number, key: string) {
    // Resolve the same upstream term on later requests. Page one is cached;
    // recomputing on a cold instance also works without a stateful cursor.
    const normalizedName = withoutSeparators(query);
    const prefix = candidatePrefix(normalizedName);
    if (prefix !== null && normalizedName.length >= 4) {
      const first = await getPage(prefix, 1, key);
      const firstMatches = matchingNames(first.result.items, query);
      if (firstMatches.length > 0 || first.result.nextPage !== null) {
        if (page > 1) {
          const next = await getPage(prefix, page, key);
          return { ...next, result: { ...next.result, items: matchingNames(next.result.items, query) }, query };
        }
        // Give an exact lookup a chance if a broad first page had no matches.
        // Keep the prefix page cursor so its remaining records stay reachable.
        const items = firstMatches.length === 0
          ? matchingNames((await getPage(normalizedName, 1, key)).result.items, query)
          : firstMatches;
        return { ...first, result: { ...first.result, items }, query };
      }
    }

    let upstreamQuery = query;
    let first = await getPage(upstreamQuery, 1, key);
    const joined = query.replaceAll(" ", "");
    if (!hasCandidates(first.result) && joined !== query) {
      upstreamQuery = joined;
      first = await getPage(upstreamQuery, 1, key);
    }
    const shortFallback = normalizedName.length === 3 && prefix !== null && !hasCandidates(first.result);
    if (shortFallback) {
      upstreamQuery = prefix;
      first = await getPage(upstreamQuery, 1, key);
    }
    const loaded = page === 1 ? first : await getPage(upstreamQuery, page, key);
    if (!shortFallback) return { ...loaded, query: upstreamQuery };
    return { ...loaded, result: { ...loaded.result, items: matchingNames(loaded.result.items, query) }, query };
  }

  return async (request) => {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
    const keys = options.publishableKeys();
    if (options.requiresPublishableKey?.(request) ?? true) {
      if (!keys.length) return reply({ detail: "음식 검색 설정을 확인해 주세요." }, 503);
      const provided = request.headers.get("apikey");
      if (!provided || !keys.includes(provided)) return reply({ detail: "음식 검색 접근을 확인해 주세요." }, 401);
    }
    if (request.method !== "GET") return reply({ detail: "허용되지 않은 요청입니다." }, 405, { Allow: "GET, OPTIONS" });
    const url = new URL(request.url);
    if (url.pathname.endsWith("/foods/health")) return reply({ status: "ok", configured: Boolean(options.apiKey().trim()) });
    if (!url.pathname.endsWith("/foods/search")) return reply({ detail: "요청한 경로가 없습니다." }, 404);
    const query = (url.searchParams.get("q") ?? "").normalize("NFKC").trim().replace(/\s+/gu, " ");
    if (url.searchParams.getAll("q").length !== 1 || query.length < 1 || query.length > 80) return reply({ detail: "검색할 음식 이름을 1–80자로 입력해 주세요." }, 422);
    const rawPage = url.searchParams.get("page") ?? "1";
    const page = Number(rawPage);
    if (url.searchParams.getAll("page").length > 1 || !/^[1-9]\d*$/.test(rawPage) || !Number.isSafeInteger(page * MAX_RESULTS)) {
      return reply({ detail: "검색 결과 페이지를 확인해 주세요." }, 422);
    }
    const key = options.apiKey().trim();
    try {
      if (!key) {
        // Temporary bridge to the existing public lookup until the new project
        // has its own MFDS key. Never forward request headers or other params.
        const previous = options.previousCatalogKey;
        if (!isPublishableKey(previous) || keys.includes(previous)) {
          return reply({ detail: "음식 검색이 아직 설정되지 않았습니다. 영양표시를 직접 입력해 주세요." }, 503);
        }
        const lookup = new URL("https://ckueipwreznrmwiuuegk.supabase.co/functions/v1/foods/search");
        lookup.search = new URLSearchParams({ q: query, page: String(page) }).toString();
        const res = await fetcher(lookup, { headers: { apikey: previous }, redirect: "error",
          signal: AbortSignal.timeout(options.timeoutMs ?? 12000) });
        if (!res.ok) {
          await res.body?.cancel();
          if (res.status === 429) throw new RateLimitError();
          throw new UpstreamError();
        }
        const data = await readBounded(res);
        if (!object(data) || !Array.isArray(data.items) || typeof data.query !== "string") throw new UpstreamError();
        return reply({ items: data.items, query: data.query, nextPage: data.nextPage ?? null });
      }
      const loaded = await search(query, page, key);
      return reply({ ...loaded.result, query: loaded.query }, 200, { "X-Food-Cache": loaded.cacheStatus });
    } catch (error) {
      if (error instanceof RateLimitError) return reply({ detail: "검색 요청이 많습니다. 잠시 후 다시 시도해 주세요." }, 429, { "Retry-After": "60" });
      // Never log/return upstream exceptions: their URLs contain MFDS_API_KEY.
      return reply({ detail: "식품 정보를 불러오지 못했습니다. 잠시 후 다시 검색하거나 영양표시를 직접 입력해 주세요." }, 502);
    }
  };
}
