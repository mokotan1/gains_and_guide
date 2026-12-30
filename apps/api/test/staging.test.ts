import assert from 'node:assert/strict';
import test from 'node:test';
import { exportSPKI, generateKeyPair, SignJWT } from 'jose';
import staging, { fixtureSubject } from '../src/staging.js';
import { recordsAlice } from './records-database.js';

const settings = {
  WEB_ORIGIN: 'https://web.example.test',
  RECORDS_AUTH_URL: 'https://auth.example.test',
  FOODS_DB: { connectionString: 'food-test' },
  RECORDS_DB: { connectionString: 'record-test' },
};

test('missing staging bindings never route to authentication, DB or external barcode APIs', async t => {
  const upstream = t.mock.method(globalThis, 'fetch', async () => { throw Error('Unexpected request'); });
  for (const key of Object.keys(settings)) {
    const env = { ...settings, [key]: undefined };
    const root = await staging.fetch(new Request('https://api.example.test/'), env);
    assert.equal((await root.json()).status, 'waiting_for_bindings');
    for (const path of ['/v1/products?code=8801007001647', '/auth/v1/settings', '/v1/records/read']) {
      const result = await staging.fetch(new Request('https://api.example.test' + path), env);
      assert.equal(result.status, 503);
      assert.match(result.headers.get('cache-control')!, /no-store/);
    }
  }
  assert.equal(upstream.mock.callCount(), 0);
});

test('configured staging routes into the normal API and never reports secrets', async () => {
  const root = await staging.fetch(new Request('https://api.example.test/'), settings);
  assert.deepEqual(await root.json(), {
    environment: 'staging', status: 'configured',
    configured: { foods: true, records: true, auth: true, web: true },
  });
  const read = new Request('https://api.example.test/v1/records/read', { method: 'POST' });
  assert.equal((await staging.fetch(read, settings)).status, 401);
});

test('fixture identities require the staging key, audience, expiry and account allowlist', async () => {
  const { publicKey, privateKey } = await generateKeyPair('ES256');
  const env = { ...settings, RECORDS_AUTH_URL: undefined, STAGING_TEST_SPKI: await exportSPKI(publicKey) };
  const api = 'https://api.example.test';
  const sign = (sub = recordsAlice, audience = api, expires = '5m', key = privateKey) =>
    new SignJWT({}).setProtectedHeader({ alg: 'ES256' }).setSubject(sub)
      .setIssuer('gg-staging-fixture').setAudience(audience).setIssuedAt().setExpirationTime(expires).sign(key);
  const request = (token: string) => new Request(api + '/v1/records/read', {
    method: 'POST', headers: { Authorization: 'Bearer ' + token },
  });
  const good = request(await sign());
  assert.equal(await fixtureSubject(good, env), recordsAlice);
  for (const bad of [await sign(crypto.randomUUID()), await sign(undefined, 'https://elsewhere.test'),
    await sign(undefined, api, '0s'), await sign(undefined, api, '5m', (await generateKeyPair('ES256')).privateKey)]) {
    assert.equal((await staging.fetch(request(bad), env)).status, 401);
  }
  assert.equal((await staging.fetch(good, { ...env, RECORDS_AUTH_URL: settings.RECORDS_AUTH_URL })).status, 503);
  assert.equal((await staging.fetch(new Request(api + '/auth/v1/signup'), env)).status, 503);
  assert.equal((await staging.fetch(new Request(api + '/v1/foods/search?q=test'), env)).status, 503);
});
