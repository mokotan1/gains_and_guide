// Explicit smoke test for the isolated, synthetic cloud environment. Never deploys.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { setTimeout as wait } from 'node:timers/promises';
import { exportSPKI, generateKeyPair, SignJWT } from 'jose';
import { chromium } from '../../web/node_modules/@playwright/test/index.mjs';

const api = 'https://gains-guide-api-staging.gains-guide.workers.dev';
const web = 'https://gains-guide-web-preview.gains-guide.workers.dev';
const { publicKey, privateKey } = await generateKeyPair('ES256');
execFileSync(process.execPath, ['scripts/build.mjs', '--staging'], {
  stdio: 'inherit',
  env: { ...process.env, GG_WEB_ORIGIN: web, GG_STAGING_TEST_SPKI: await exportSPKI(publicKey) },
});
console.log('Staging build ready. Waiting up to four minutes for a separate deployment.');
const token = sub => new SignJWT({}).setProtectedHeader({ alg: 'ES256' }).setIssuer('gg-staging-fixture')
  .setAudience(api).setSubject(sub).setIssuedAt().setExpirationTime('6m').sign(privateKey);
const a = await token('32651337-e2c2-4fde-ab46-b88313d7dc01');
const b = await token('e6dc30bb-42c2-4a2b-80ad-8dbdfea5bde0');
const browser = await chromium.launch({ executablePath: process.env.GG_CHROMIUM || undefined });
try {
  const p = await browser.newPage({ serviceWorkers: 'block' });
  // Simulate the allowed origin locally without loading or changing the public preview.
  await p.route(web + '/**', route => route.fulfill({ contentType: 'text/html', body: '<!doctype html>' }));
  await p.goto(web + '/');
  const call = (path, body, key) => p.evaluate(async ({ url, body, key }) => {
    const response = await fetch(url, {
      method: body ? 'POST' : 'GET', credentials: 'omit', redirect: 'error',
      headers: { ...(body && { 'Content-Type': 'application/json' }), ...(key && { Authorization: 'Bearer ' + key }) },
      body: JSON.stringify(body), signal: AbortSignal.timeout(20000),
    });
    return { status: response.status, data: await response.json(), cache: response.headers.get('cache-control') };
  }, { url: api + path, body, key });
  const read = { p_input: { date: '2027-01-08' } };
  const readPath = '/v1/records/read';
  const end = Date.now() + 240000;
  let first;
  while (Date.now() < end) {
    first = await call(readPath, read, a).catch(() => undefined);
    if (first && first.status !== 401) break;
    await wait(5000);
  }
  assert.equal(first?.status, 200, 'Expected signed synthetic read, got ' + first?.status);
  assert.match(first.cache, /no-store/);
  assert.equal((await call(readPath, read)).status, 401);
  assert.equal((await call(readPath, read, 'invalid')).status, 401);
  const catalog = await call('/v1/foods/catalog?group_mask=1&store_mask=2');
  assert.equal(catalog.status, 200);
  assert.equal(catalog.data[0]?.item.code, 'P-FAKE');
  const product = await call('/v1/products?code=8801007001647');
  assert.equal(product.data.status, 'found');
  console.log('PASS catalog, barcode, CORS, private caching and unauthorized requests');
  const version = first.data.records.find(row => row.kind === 'goal')?.version ?? 0;
  const save = { p_input: {
    request_id: randomUUID(), expected_version: version, kind: 'goal', id: 'goal', date: '1970-01-01',
    data: { mode: 'expenditureMinusDeficit', factor: 1.3, deficit: 300 },
  } };
  for (const path of ['/v1/records/save', '/rest/v1/rpc/save_record_v1']) {
    const response = await call(path, save, a);
    assert.equal(response.status, 200);
    assert.deepEqual(response.data, { version: version + 1 });
  }
  const stale = { p_input: { ...save.p_input, request_id: randomUUID() } };
  assert.equal((await call('/v1/records/save', stale, a)).status, 409);
  assert.deepEqual((await call(readPath, read, b)).data, { records: [] });
  const seen = (await call(readPath, read, a)).data.records;
  assert.equal(seen.length, 1);
  assert.equal(seen[0].version, version + 1);
  console.log('PASS cloud read/write, idempotent retry, stale version rejection and account isolation');
} finally { await browser.close(); }
