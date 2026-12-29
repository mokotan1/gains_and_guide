import assert from 'node:assert/strict';
import test from 'node:test';
import { createApp } from '../src/worker.js';
import { recordSubject } from '../src/identity.js';
import { recordsAlice } from './records-database.js';

const env = { WEB_ORIGIN: 'https://web.example.test', RECORDS_AUTH_URL: 'https://auth.example.test/' };

test('records authentication accepts only an authenticated user from the configured provider', async t => {
  const request = new Request('https://api.example.test', { headers: { authorization: 'Bearer synthetic' } });
  const valid = { id: recordsAlice, role: 'authenticated' };
  let response: Response;
  t.mock.method(globalThis, 'fetch', async (address: string, init: RequestInit) => {
    assert.equal(address, env.RECORDS_AUTH_URL + 'user');
    assert.equal(init.redirect, 'manual');
    assert.equal(new Headers(init.headers).get('authorization'), 'Bearer synthetic');
    return response;
  });
  for (const user of [{ ...valid, is_anonymous: true }, { ...valid, role: 'anon' }, { ...valid, id: 'bad' }, {}]) {
    response = Response.json(user);
    await assert.rejects(recordSubject(request, env), { status: 401 });
  }
  response = Response.redirect('https://untrusted.example.test');
  await assert.rejects(recordSubject(request, env), { status: 503 });
  response = Response.json(valid);
  assert.equal(await recordSubject(request, env), recordsAlice);
  await assert.rejects(recordSubject(request, { RECORDS_AUTH_URL: 'http://auth.example.test' }), { status: 503 });
});

test('gateway bounds callback destinations, methods and forwarded headers', async t => {
  const app = createApp();
  let destination = 'https://web.example.test/?code=synthetic';
  const fetcher = t.mock.method(globalThis, 'fetch', async (address: string, init: RequestInit) => {
    assert.equal(init.redirect, 'manual');
    assert.equal(new URL(address).origin, 'https://auth.example.test');
    const headers = new Headers(init.headers);
    for (const key of ['cookie', 'apikey', 'authorization', 'x-forwarded-host']) assert.ok(!headers.has(key));
    return new Response(null, { status: 302, headers: { location: destination, 'set-cookie': 'ignored' } });
  });
  const call = (path: string) => app.request('/auth/v1/' + path, {
    headers: { authorization: 'Bearer worker-client', apikey: 'ignored', cookie: 'ignored', 'x-forwarded-host': 'invalid.example' },
  }, env);
  for (const path of ['admin/users', 'signup', 'token', 'callback?redirect_to=https://bad.example']) {
    assert.ok([400, 404].includes((await call(path)).status));
  }
  assert.equal(fetcher.mock.callCount(), 0);
  for (const target of [destination, 'com.gainsandguide.records://auth/callback?code=synthetic']) {
    destination = target;
    const result = await call('callback');
    assert.equal(result.headers.get('location'), target);
    assert.equal(result.headers.get('set-cookie'), null);
    assert.equal(result.headers.get('cache-control'), 'private, no-store');
  }
  destination = 'https://untrusted.example.test';
  assert.equal((await call('callback')).status, 503);
  destination = 'https://accounts.google.com/o/oauth2/v2/auth';
  assert.equal((await call('authorize')).status, 302);
  assert.equal((await call('callback')).status, 503);
});
