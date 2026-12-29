import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from 'jose';
import type { Action, AdminStore, Dashboard } from '../contract.js';
import { createApp } from './app.js';
import { createDemoAuth } from './local-auth.js';
import { createWorker } from './worker.js';

const origin = 'http://127.0.0.1:4173';
const password = 'example-long-test-password';
const authorization = `Basic ${Buffer.from(`admin:${password}`).toString('base64')}`;
const dashboard: Dashboard = {
  today: '2026-12-29',
  users: { total: 0, today: 0, week: 0, inactive: 0, providers: [] },
  activity: [],
  retention: { d1: { eligible: 0, returned: 0 }, d7: { eligible: 0, returned: 0 } },
  misses: [],
  api: { requests: 0, failures: 0, errors: [] },
  members: [],
  tickets: [],
  notices: [],
  audit: [],
};
const makeStore = () => {
  const actions: { action: Action; actor: string }[] = [];
  const store: AdminStore = {
    async dashboard() { return dashboard; },
    async execute(action, actor) { actions.push({ action, actor }); },
  };
  return { store, actions };
};

test('the demo refuses startup without a long password and protects every route', async () => {
  assert.throws(() => createDemoAuth(undefined));
  assert.throws(() => createDemoAuth('short'));
  const { store } = makeStore();
  let assetReads = 0;
  const app = createApp({
    origin,
    authenticate: createDemoAuth(password),
    challenge: 'Basic realm="demo"',
    store,
    demo: true,
    assets: { async fetch() { assetReads++; return new Response('private'); } },
  });
  for (const path of ['/', '/admin.css', '/api/dashboard', '/api/actions']) {
    const response = await app.request(origin + path);
    assert.equal(response.status, 401);
    assert.equal(response.headers.get('WWW-Authenticate'), 'Basic realm="demo"');
    assert.equal(response.headers.get('Cache-Control'), 'private, no-store');
  }
  assert.equal(assetReads, 0);
  assert.equal((await app.request(origin + '/', { headers: { authorization: 'Basic YTpi' } })).status, 401);
  assert.equal((await app.request('http://other.example/', { headers: { authorization } })).status, 403);
  assert.equal(await (await app.request(origin + '/', { headers: { authorization } })).text(), 'private');
  assert.equal(assetReads, 1);
  const response = await app.request(origin + '/api/dashboard', { headers: { authorization } });
  assert.deepEqual(await response.json(), { ...dashboard, actor: 'admin', demo: true });
});

test('actions require authentication, same origin, and a bounded JSON action', async () => {
  const { store, actions } = makeStore();
  const app = createApp({ origin, authenticate: createDemoAuth(password), store, demo: true });
  const post = (body: string, headers: Record<string, string>) =>
    app.request(origin + '/api/actions', { method: 'POST', headers, body });
  const headers = { authorization, origin, 'Content-Type': 'application/json; charset=UTF-8' };
  const valid = JSON.stringify({ kind: 'suspend', id: 'member-1' });
  assert.equal((await post(valid, { origin, 'Content-Type': 'application/json' })).status, 401);
  assert.equal((await post(valid, { ...headers, origin: 'http://other.example' })).status, 403);
  assert.equal((await post(valid, { authorization, 'Content-Type': 'application/json' })).status, 403);
  assert.equal((await post(valid, { ...headers, 'Content-Type': 'text/plain' })).status, 415);
  assert.equal((await post('{', headers)).status, 400);
  assert.equal((await post(JSON.stringify({ kind: 'delete', id: 'a', actor: 'spoof' }), headers)).status, 400);
  assert.equal((await post(JSON.stringify({ kind: 'notice', title: 'x'.repeat(101), body: 'a', published: false }), headers)).status, 400);
  assert.equal((await post(JSON.stringify({ kind: 'notice', title: 'a', body: 'x'.repeat(3001), published: false }), headers)).status, 400);
  assert.equal((await post('x'.repeat(24 * 1024 + 1), headers)).status, 413);
  assert.equal(actions.length, 0);
  assert.equal((await post(valid, headers)).status, 200);
  assert.deepEqual(actions, [{ action: { kind: 'suspend', id: 'member-1' }, actor: 'admin' }]);
});

test('production requires valid signed Access claims and a store before serving assets or API', async () => {
  const { store } = makeStore();
  const issuer = 'https://synthetic.cloudflareaccess.com';
  const adminOrigin = 'https://admin.example.test';
  const email = 'admin@example.test';
  const audience = 'synthetic-audience';
  const { publicKey, privateKey } = await generateKeyPair('RS256');
  const { privateKey: wrongKey } = await generateKeyPair('RS256');
  const jwk = await exportJWK(publicKey);
  const localKeys = createLocalJWKSet({ keys: [{ ...jwk, kid: 'synthetic' }] });
  const worker = createWorker((configuredIssuer) => {
    assert.equal(configuredIssuer, issuer);
    return localKeys;
  });
  let assetReads = 0;
  const env = {
    ADMIN_ORIGIN: adminOrigin,
    ACCESS_TEAM_DOMAIN: issuer,
    ACCESS_AUDIENCE: audience,
    ADMIN_EMAILS: email,
    ADMIN_STORE: store,
    ASSETS: { async fetch() { assetReads++; return new Response('private'); } },
  };
  const mint = ({
    iss = issuer, aud = audience, who = email, exp = Math.floor(Date.now() / 1000) + 600, key = privateKey,
  } = {}) => new SignJWT({ email: who }).setProtectedHeader({ alg: 'RS256', kid: 'synthetic' })
    .setIssuer(iss).setAudience(aud).setSubject('synthetic-user').setExpirationTime(exp).sign(key);
  const fetch = (path: string, token?: string, bindings: Parameters<typeof worker.fetch>[1] = env) => worker.fetch(
    new Request(adminOrigin + path, { headers: token ? { 'Cf-Access-Jwt-Assertion': token } : {} }),
    bindings,
  );
  const badTokens = [
    undefined, 'invalid', await mint({ key: wrongKey }), await mint({ iss: 'https://other.cloudflareaccess.com' }),
    await mint({ aud: 'other' }), await mint({ exp: 1 }), await mint({ who: 'outsider@example.test' }),
  ];
  for (const token of badTokens) {
    assert.equal((await fetch('/', token)).status, 401);
    assert.equal((await fetch('/api/dashboard', token)).status, 401);
  }
  assert.equal(assetReads, 0);
  const valid = await mint();
  assert.equal((await fetch('/', valid, { ...env, ACCESS_TEAM_DOMAIN: 'https://wrong.test' })).status, 503);
  assert.equal((await fetch('/', valid, { ...env, ADMIN_STORE: undefined })).status, 503);
  assert.equal((await fetch('/api/dashboard', valid, { ...env, ADMIN_STORE: undefined })).status, 503);
  assert.equal(assetReads, 0);
  assert.equal(await (await fetch('/', valid)).text(), 'private');
  assert.equal((await fetch('/secret', valid)).headers.get('Cache-Control'), 'private, no-store');
  assert.deepEqual(await (await fetch('/api/dashboard', valid)).json(), { ...dashboard, actor: email, demo: false });
});
