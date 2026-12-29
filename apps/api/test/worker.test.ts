import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import test from 'node:test';
import { anonymous } from '../src/auth.js';
import { createApp } from '../src/worker.js';
import { testDatabase } from './database.js';

const env = { AUTH_JWT_SECRET: randomBytes(32).toString('hex') };

test('the Worker refuses missing credentials and unavailable bindings before querying data', async () => {
  let connections = 0;
  const app = createApp(async () => {
    connections++;
    throw new Error('should not connect');
  });
  const path = '/strength/profile/me';
  assert.equal((await app.request(path, {}, {})).status, 503);
  assert.equal((await app.request(path, {}, env)).status, 401);
  assert.equal((await app.request(path, { headers: { authorization: 'Bearer invalid' } }, env)).status, 401);
  assert.equal(connections, 0);
  const anonymousResponse = await app.request('/auth/anonymous', { method: 'POST' }, env);
  assert.match(anonymousResponse.headers.get('cache-control')!, /no-store/);
  const headers = { authorization: 'Bearer ' + (await anonymousResponse.json()).access_token };
  const response = await createApp().request(path, { headers }, env);
  assert.equal(response.status, 503);
  assert.equal((await response.json()).detail, 'Strength API requires DATABASE_URL (Postgres pool)');
});

test('HTTP bounds, empty season behavior and per-request cleanup match the app contract', async t => {
  const db = await testDatabase();
  t.after(() => db.close());
  let opened = 0;
  let closed = 0;
  const app = createApp(async () => {
    opened++;
    return { ...db, async close() { closed++; } };
  });
  const headers = { authorization: 'Bearer ' + (await anonymous(env)).access_token, 'content-type': 'application/json' };
  const request = (path: string, method = 'GET', body?: unknown) =>
    app.request('/strength/' + path, { headers, method, body: JSON.stringify(body) }, env);
  assert.deepEqual(await (await request('seasons/current')).json(), { season: null });
  assert.deepEqual(await (await request('profile/me')).json(), { profile: null });
  for (const path of ['records/me', 'rank/me', 'leaderboard']) {
    assert.equal((await request(path)).status, 404);
    assert.equal((await request(path + '?season_id=bad')).status, 400);
  }
  for (const path of ['leaderboard?limit=0', 'leaderboard?limit=101', 'leaderboard?offset=-1',
    'records/me?recent_limit=21', 'records/me?recent_limit=2.5']) {
    assert.equal((await request(path)).status, 422);
  }
  const lift = { lift_type: 'bench', weight_kg: 80, reps: 3 };
  assert.equal((await request('lifts', 'POST', lift)).status, 404);
  for (const bad of [{ reps: 13 }, { reps: 1.1 }, { weight_kg: 0 }, { weight_kg: 501 },
    { lift_type: 'other' }, { session_date: '2026-02-29' }]) {
    assert.equal((await request('lifts', 'POST', { ...lift, ...bad })).status, 422);
  }
  for (const bad of [null, [], { body_weight_kg: 251 }, { display_alias: 'a'.repeat(25) },
    { competition_opted_in: 'invalid' }]) {
    assert.equal((await request('profile/me', 'PUT', bad)).status, 422);
  }
  assert.equal((await request('profile/me', 'PUT', { padding: 'x'.repeat(16384) })).status, 413);
  assert.equal(opened, closed);
});
