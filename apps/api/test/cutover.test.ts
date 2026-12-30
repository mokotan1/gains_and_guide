import assert from 'node:assert/strict';
import test from 'node:test';
import { createApp } from '../src/worker.js';

test('public Worker exposes only the active services, even with old settings present', async () => {
  const env = {
    WEB_ORIGIN: 'https://web.example.test',
    RECORDS_AUTH_URL: 'https://auth.example.test',
    HYPERDRIVE: { connectionString: 'unused' },
    AUTH_JWT_SECRET: 'unused',
  };
  const app = createApp();
  for (const [method, path] of [
    ['GET', '/strength/seasons/current'], ['POST', '/strength/lifts'],
    ['GET', '/competition/leaderboard'], ['POST', '/auth/anonymous'],
  ]) {
    assert.equal((await app.request(path, { method }, env)).status, 404, path);
  }
  const status = await app.request('/', {}, env);
  assert.deepEqual((await status.json()).configured, { foods: false, records: false, auth: true });
  assert.equal((await app.request('/rest/v1/rpc/read_records_v1', { method: 'POST' }, env)).status, 401);
});
