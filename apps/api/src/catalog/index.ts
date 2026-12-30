import { Hono } from 'hono';
import { createFoodHandler } from '../../../../supabase/functions/foods/handler.ts';
import { parsePublishableKeys } from '../../../../supabase/functions/_shared/publishable_keys.ts';
import { decodeKoreanRows } from '../../../../supabase/functions/products/korea.ts';
import { lookup, miss, type Lookup } from '../../../../supabase/functions/products/lookup.ts';
import { valid } from '../../../../supabase/functions/products/product.ts';
import { connect, type Connection } from '../postgres.js';

export type CatalogEnv = {
  FOODS_DB?: { connectionString: string };
  MFDS_API_KEY?: string;
  USDA_API_KEY?: string;
  SUPABASE_PUBLISHABLE_KEYS?: string;
};

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'apikey, authorization, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Cache-Control': 'no-store',
};
const json = (body: unknown, status = 200) => Response.json(body, { status, headers });
const preflight = () => new Response(null, { status: 204, headers });
const authorized = (request: Request, rawKeys: string | undefined) =>
  parsePublishableKeys(rawKeys).includes(request.headers.get('apikey') ?? '');

function integer(params: URLSearchParams, name: string): number | undefined {
  const values = params.getAll(name);
  if (values.length === 0) return 0;
  if (values.length !== 1 || !/^-?\d+$/.test(values[0])) return;
  const value = Number(values[0]);
  if (value >= -2147483648 && value <= 2147483647) return value;
}

function permit(events: number[], limit: number): boolean {
  const now = Date.now();
  while (events.length && events[0] <= now - 60_000) events.shift();
  if (events.length >= limit) return false;
  events.push(now);
  return true;
}

export function catalogRoutes(open = connect, catalogOnly = false) {
  const app = new Hono<{ Bindings: CatalogEnv }>();
  const cache = new Map<string, { until: number; result: Lookup }>();
  const pending = new Map<string, Promise<Lookup>>();
  const timestamps: number[] = [];
  const writes: number[] = [];
  let foodHandler: {
    apiKey: string | undefined;
    keys: string | undefined;
    handle: ReturnType<typeof createFoodHandler>;
  } | undefined;

  async function withDatabase<T>(env: CatalogEnv, run: (db: Connection) => Promise<T>): Promise<T> {
    const db = await open({ HYPERDRIVE: env.FOODS_DB });
    try {
      return await run(db);
    } finally {
      await db.close().catch(() => {});
    }
  }

  async function koreanLookup(env: CatalogEnv, code: string) {
    const rows = await withDatabase(env, db => db.query(
      `select m.gtin14, m.status, m.report_no, to_jsonb(f) as food, to_jsonb(d) as detail
       from public.c005_barcode_map m
       left join public.mfds_food_catalog f on f.code = m.food_code
       left join public.c005_product_details d on d.gtin14 = m.gtin14
       where m.gtin14 = $1`,
      [code.padStart(14, '0')],
    ));
    return decodeKoreanRows(code, rows);
  }

  async function resolveProduct(env: CatalogEnv, code: string): Promise<Lookup | null> {
    const hit = cache.get(code);
    if (hit && hit.until > Date.now()) return hit.result;
    const task = pending.get(code);
    if (task) return task;
    if (!permit(timestamps, 15)) return null;
    const request = catalogOnly ? koreanLookup(env, code)
      : lookup(code, id => koreanLookup(env, id), env.USDA_API_KEY || 'DEMO_KEY');
    pending.set(code, request);
    try {
      const result = await request;
      if (cache.size >= 256) {
        const oldest = cache.keys().next().value;
        if (oldest !== undefined) cache.delete(oldest);
      }
      cache.set(code, { result, until: Date.now() + (result.status === 'found' ? 3_600_000 : 60_000) });
      return result;
    } finally {
      pending.delete(code);
    }
  }

  for (const path of ['/rest/v1/rpc/search_mfds', '/v1/foods/catalog']) {
    app.options(path, preflight);
    app.get(path, async c => {
      if (path.startsWith('/rest/') && !authorized(c.req.raw, c.env.SUPABASE_PUBLISHABLE_KEYS)) {
        return json({ detail: 'Catalog access denied' }, 401);
      }
      const params = new URL(c.req.url).searchParams;
      const term = params.get('term') ?? '';
      const mask = integer(params, 'group_mask');
      const store = integer(params, 'store_mask');
      const offset = integer(params, 'page_offset');
      if (params.getAll('term').length > 1 || Array.from(term).length > 80 || term.includes('\0') ||
          mask === undefined || store === undefined || offset === undefined) {
        return json({ detail: 'Invalid catalog search' }, 422);
      }
      try {
        const rows = await withDatabase(c.env, db => db.query<{ item: unknown; total: string | number | null }>(
          'select item, total from public.search_mfds($1::text, $2::int, $3::int, $4::int)',
          [term, mask, store, offset],
        ));
        return json(rows.map(({ item, total }) => ({ item, total: total === null ? null : Number(total) })));
      } catch {
        return json({ detail: 'Food catalog unavailable' }, 503);
      }
    });
  }

  for (const path of ['/rest/v1/mfds_food_catalog', '/v1/foods/catalog/by-codes']) {
    app.options(path, preflight);
    app.get(path, async c => {
      if (path.startsWith('/rest/') && !authorized(c.req.raw, c.env.SUPABASE_PUBLISHABLE_KEYS)) {
        return json({ detail: 'Catalog access denied' }, 401);
      }
      const params = new URL(c.req.url).searchParams;
      const match = /^in\.\(([A-Za-z0-9_-]{1,60}(?:,[A-Za-z0-9_-]{1,60}){0,29})\)$/.exec(params.get('code') ?? '');
      if (params.getAll('code').length !== 1 || !match) {
        return json({ detail: 'Invalid catalog codes' }, 422);
      }
      try {
        const rows = await withDatabase(c.env, db => db.query(
          'select * from public.mfds_food_catalog where code = any($1::text[]) order by rid',
          [match[1].split(',')],
        ));
        return json(rows);
      } catch {
        return json({ detail: 'Food catalog unavailable' }, 503);
      }
    });
  }

  for (const path of ['/functions/v1/products', '/v1/products', '/products']) {
    app.options(path, preflight);
    app.get(path, async c => {
      if (path.startsWith('/functions/') && !authorized(c.req.raw, c.env.SUPABASE_PUBLISHABLE_KEYS)) {
        return json({ item: null }, 401);
      }
      const params = new URL(c.req.url).searchParams;
      const code = params.get('code') ?? '';
      if (!valid(code)) return json({ item: null }, 422);
      try {
        const result = await resolveProduct(c.env, code);
        if (!result) return json({ item: null }, 429);
        const event = catalogOnly ? undefined : miss(params, result);
        if (event) {
          if (!permit(writes, 60)) return json({ item: null }, 429);
          try {
            await withDatabase(c.env, db => db.query(
              'select public.record_barcode_miss($1::text, $2::text, $3::text)',
              [event.gtin14, event.platform, event.input_method],
            ));
          } catch {
            console.warn('Barcode miss counter unavailable');
          }
        }
        if (result.status === 'found') return json({ item: result.item, status: result.status });
        return json({
          item: null,
          status: result.status,
          reason: result.reason,
          hint: result.status === 'incomplete' ? result.hint : undefined,
          candidates: result.status === 'ambiguous' ? result.candidates : undefined,
        });
      } catch {
        return json({ item: null }, 502);
      }
    });
    app.all(path, () => json({ item: null }, 405));
  }

  for (const base of ['/functions/v1/foods', '/v1/foods', '/foods']) {
    for (const endpoint of ['search', 'health']) {
      app.all(`${base}/${endpoint}`, c => {
        const { MFDS_API_KEY, SUPABASE_PUBLISHABLE_KEYS } = c.env;
        if (!foodHandler || foodHandler.apiKey !== MFDS_API_KEY || foodHandler.keys !== SUPABASE_PUBLISHABLE_KEYS) {
          const keys = parsePublishableKeys(SUPABASE_PUBLISHABLE_KEYS);
          foodHandler = {
            apiKey: MFDS_API_KEY,
            keys: SUPABASE_PUBLISHABLE_KEYS,
            handle: createFoodHandler({
              apiKey: () => MFDS_API_KEY ?? '',
              publishableKeys: () => keys,
              requiresPublishableKey: request => new URL(request.url).pathname.startsWith('/functions/'),
            }),
          };
        }
        return foodHandler.handle(c.req.raw);
      });
    }
  }
  return app;
}
