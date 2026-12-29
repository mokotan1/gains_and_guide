import assert from 'node:assert/strict';
import test from 'node:test';
import { PGlite } from '@electric-sql/pglite';
import { catalogRoutes, type CatalogEnv } from '../src/catalog/index.js';
import { seedCatalogFixture } from './catalog-fixture.js';

test('catalog Worker serves the SQL snapshot, product fallbacks, and MFDS search', async t => {
  const db = new PGlite();
  t.after(() => db.close());
  const { packed } = await seedCatalogFixture(db);
  let opens = 0;
  let closes = 0;
  const app = catalogRoutes(async bindings => {
    assert.deepEqual(bindings.HYPERDRIVE, { connectionString: 'synthetic' });
    opens++;
    return {
      async query<T>(sql: string, params: unknown[] = []) { return (await db.query<T>(sql, params)).rows; },
      async transaction() { throw new Error('Unexpected transaction'); },
      async close() { closes++; },
    };
  });
  const env: CatalogEnv = {
    FOODS_DB: { connectionString: 'synthetic' },
    MFDS_API_KEY: 'synthetic-mfds', USDA_API_KEY: 'synthetic-usda',
    SUPABASE_PUBLISHABLE_KEYS: '{"default":"sb_publishable_synthetic","rejected":"sb_secret_synthetic"}',
  };
  const request = (path: string, init?: RequestInit) => app.request(path, init, env);
  const upstream: string[] = [];
  t.mock.method(globalThis, 'fetch', async (input: URL, options: RequestInit) => {
    assert.equal(options.redirect, 'error');
    upstream.push(input.hostname);
    switch (input.hostname) {
      case 'world.openfoodfacts.org':
        return Response.json({ status: 0, code: '4006381333931' }, { status: 404 });
      case 'api.nal.usda.gov':
        assert.equal(input.searchParams.get('api_key'), 'synthetic-usda');
        return Response.json({ foods: [], totalHits: 0 });
      case 'apis.data.go.kr':
        assert.equal(input.searchParams.get('serviceKey'), 'synthetic-mfds');
        return Response.json({ response: { header: { resultCode: '03' } } });
      default:
        assert.fail('Unexpected upstream request');
    }
  });

  const result = await request('/v1/foods/catalog?group_mask=1&store_mask=2');
  assert.equal(result.status, 200);
  const [entry] = await result.json() as { item: { code: string; nutrients_z: string }; total: number }[];
  assert.equal(entry.item.code, 'P-FAKE');
  assert.equal(entry.item.nutrients_z, packed);
  assert.equal(entry.total, 1);
  assert.deepEqual(await (await request('/v1/foods/catalog?store_mask=1')).json(), []);
  assert.equal((await request('/v1/foods/catalog?group_mask=2147483648')).status, 422);
  const codes = await request('/v1/foods/catalog/by-codes?code=in.(P-FAKE,OTHER)');
  assert.deepEqual(await codes.json(), [entry.item]);
  assert.equal((await request('/rest/v1/mfds_food_catalog?code=in.(P-FAKE)')).status, 401);
  assert.equal((await request('/v1/foods/catalog/by-codes?code=eq.P-FAKE')).status, 422);
  const compatibilityAuth = { headers: { apikey: 'sb_publishable_synthetic' } };
  const legacy = await request('/rest/v1/rpc/search_mfds?term=%EC%8B%9C%ED%97%98', compatibilityAuth);
  assert.deepEqual(await legacy.json(), [entry]);

  assert.equal((await request('/functions/v1/products?code=8801007001647')).status, 401);
  const product = await request('/v1/products?code=8801007001647');
  assert.deepEqual(await product.json(), {
    item: {
      code: '8801007001647', source: 'mfds', name: '시험식품', unit: 'g', basis: 100, kcal: 0,
      manufacturer: null, sourceDate: null, nutrients: { su: 0, na: 12 },
    },
    status: 'found',
  });
  const review = await request('/products?code=8801045890418');
  assert.equal((await review.json() as { reason: string }).reason, 'name_mismatch');
  assert.deepEqual(upstream, []);

  const missPath = '/v1/products?code=4006381333931&platform=app&input_method=scan';
  for (const path of [missPath, missPath.replace('/v1/', '/functions/v1/')]) {
    assert.deepEqual(await (await request(path, compatibilityAuth)).json(), { item: null, status: 'not_found' });
  }
  assert.deepEqual(upstream, ['world.openfoodfacts.org', 'api.nal.usda.gov']);
  const counts = await db.query('select miss_count::int from barcode_misses.daily_counts');
  assert.deepEqual(counts.rows, [{ miss_count: 2 }]);

  assert.deepEqual(await (await request('/v1/foods/health')).json(), { status: 'ok', configured: true });
  assert.equal((await request('/functions/v1/foods/search?q=밥')).status, 401);
  const search = await request('/v1/foods/search?q=밥');
  assert.deepEqual(await search.json(), { items: [], nextPage: null, query: '밥' });
  const cached = await request('/functions/v1/foods/search?q=밥', compatibilityAuth);
  assert.equal(cached.headers.get('x-food-cache'), 'hit');
  assert.equal(upstream.filter(host => host === 'apis.data.go.kr').length, 1);
  assert.equal((await request('/v1/foods/search', { method: 'OPTIONS' })).status, 204);
  assert.equal((await request('/v1/products', { method: 'POST' })).status, 405);
  assert.equal(opens, closes);
});
