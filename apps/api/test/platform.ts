import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { PGlite } from '@electric-sql/pglite';
import { PGLiteSocketServer } from '@electric-sql/pglite-socket';
import type { Miniflare } from 'miniflare';
import { seedCatalogFixture } from './catalog-fixture.js';
import { createRecordsFixture } from './records-database.js';
import { startWorker } from './runtime.js';

const host = '127.0.0.1';
const origin = 'http://127.0.0.1:3217';
const flutter = process.argv.includes('--flutter');
const serve = flutter || process.argv.includes('--serve');
const ids = Array.from({ length: 24 }, () => randomUUID());

// Local-only session double. CI can replace it and the records socket with
// the disposable GoTrue/PostgreSQL pair in infra/records/compose.yaml.
function syntheticAuth() {
  type User = { id: string; email: string; role: string; app_metadata: object; user_metadata: object };
  const users = new Map<string, { user: User; password: string }>();
  const sessions = new Map<string, User>();
  return createServer(async (req, res) => {
    res.setHeader('Content-Type', 'application/json');
    const token = req.headers.authorization ?? '';
    const path = req.url?.split('?')[0];
    if (path === '/user' && sessions.has(token)) return res.end(JSON.stringify(sessions.get(token)));
    if (path === '/logout') {
      sessions.delete(token);
      return res.writeHead(204).end();
    }
    if (path === '/signup' || path === '/token') {
      let body = '';
      for await (const part of req) body += part;
      const { email, password } = JSON.parse(body || '{}');
      if (path === '/signup' && ids.length && typeof email === 'string' && email.endsWith('@example.com')) {
        users.set(email, { password, user: {
          id: ids.pop()!, email, role: 'authenticated', app_metadata: { provider: 'email' }, user_metadata: {},
        } });
      }
      const account = users.get(email);
      if (account && account.password === password) {
        const access_token = randomUUID();
        sessions.set('Bearer ' + access_token, account.user);
        return res.end(JSON.stringify({
          access_token, refresh_token: randomUUID(), expires_in: 3600, token_type: 'bearer', user: account.user,
        }));
      }
    }
    res.writeHead(401).end('{}');
  });
}

async function exercise(url: URL, barcode: string, code: string) {
  const get = (path: string, init?: RequestInit) => fetch(new URL(path, url), init);
  const post = (path: string, body: object, authorization = 'Bearer worker-client') =>
    get(path, { method: 'POST', headers: { origin, authorization, 'Content-Type': 'application/json' },
      body: JSON.stringify(body) });
  const rpc = '/rest/v1/rpc/read_records_v1';
  assert.deepEqual((await (await get('/')).json() as { configured: object }).configured,
    { foods: true, records: true, auth: true });
  assert.equal((await get('/strength/seasons/current')).status, 404);
  assert.equal((await get('/competition/leaderboard')).status, 404);
  assert.equal((await post('/auth/anonymous', {})).status, 404);
  const preflight = await get(rpc, { method: 'OPTIONS', headers: { origin } });
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('access-control-allow-origin'), origin);
  assert.equal((await get(rpc, { method: 'OPTIONS', headers: { origin: 'https://invalid.example' } })).status, 403);
  assert.equal((await get('/auth/v1/admin/users')).status, 404);
  assert.equal((await post('/auth/v1/signup?redirect_to=https://invalid.example', {})).status, 400);
  const read = { p_input: { date: '2027-01-08' } };
  assert.equal((await post(rpc, read)).status, 401);
  const login = async () => {
    const res = await post('/auth/v1/signup', { email: randomUUID() + '@example.com', password: randomUUID() });
    assert.equal(res.status, 200);
    const session = await res.json() as { access_token: string };
    assert.ok(session.access_token);
    return 'Bearer ' + session.access_token;
  };
  const a = await login();
  const b = await login();
  const save = { p_input: {
    request_id: randomUUID(), expected_version: 0, kind: 'goal', id: 'goal', date: '1970-01-01',
    data: { mode: 'expenditureMinusDeficit', factor: 1.3, deficit: 300 },
  } };
  for (const path of ['/rest/v1/rpc/save_record_v1', '/v1/records/save']) {
    const result = await post(path, save, a);
    assert.equal(result.status, 200);
    assert.deepEqual(await result.json(), { version: 1 });
  }
  assert.deepEqual(await (await post(rpc, read, b)).json(), { records: [] });
  assert.equal(((await (await post(rpc, read, a)).json()) as { records: unknown[] }).records.length, 1);
  assert.ok((await post('/auth/v1/logout', {}, a)).ok);
  assert.equal((await post(rpc, read, a)).status, 401);
  const catalog = await get('/v1/foods/catalog?group_mask=1&store_mask=2');
  assert.equal((await catalog.json() as { item: { code: string } }[])[0].item.code, code);
  const product = await get('/v1/products?code=' + barcode);
  assert.equal((await product.json() as { status: string }).status, 'found');
  console.log('PASS packaged Worker: CORS, identity, account isolation, replay, logout, catalog and barcode');
}

const sockets: PGLiteSocketServer[] = [];
const databases: PGlite[] = [];
async function connection(db: PGlite) {
  databases.push(db);
  const server = new PGLiteSocketServer({ db, host, port: 0, maxConnections: 4 });
  sockets.push(server);
  await server.start();
  return 'postgres://postgres:pilot@' + server.getServerConn() + '/postgres';
}

const auth = syntheticAuth();
let worker: Miniflare | undefined;
try {
  const foods = new PGlite();
  const { barcode, code } = await seedCatalogFixture(foods);
  const FOODS_DB = await connection(foods);
  let RECORDS_DB: string, RECORDS_AUTH_URL: string;
  if (serve && process.env.TEST_DOCKER_WORKER === '1') {
    const password = process.env.LOCAL_DB_PASSWORD;
    if (!password || !/^[0-9a-f]{40}$/.test(password)) throw Error('Expected disposable Docker database');
    RECORDS_DB = 'postgres://local_api:' + password + '@127.0.0.1:55432/postgres';
    RECORDS_AUTH_URL = 'http://127.0.0.1:55321/auth/v1';
  } else {
    RECORDS_DB = await connection((await createRecordsFixture(ids)).db);
    auth.listen(0, host);
    await once(auth, 'listening');
    RECORDS_AUTH_URL = 'http://' + host + ':' + (auth.address() as AddressInfo).port;
  }
  worker = await startWorker({ FOODS_DB, RECORDS_DB }, { RECORDS_AUTH_URL, WEB_ORIGIN: origin }, serve ? 55331 : 0);
  const url = await worker.ready;
  assert.equal(url.hostname, host);
  if (flutter) {
    const windows = process.platform === 'win32';
    const args = [
      'test', '--no-pub', '--reporter=expanded', '--dart-define=RECORDS_TARGET=local',
      '--dart-define=LOCAL_SYNC_TEST=true', '--dart-define=LOCAL_WORKER_TEST=true',
      '--dart-define=GG_API_ORIGIN=http://127.0.0.1:55331', 'test/features/records/data/local_records_test.dart',
    ];
    try {
      const result = await promisify(execFile)(
        windows ? 'cmd.exe' : 'flutter', windows ? ['/d', '/c', 'flutter', ...args] : args,
        { cwd: new URL('../../../', import.meta.url), windowsHide: true, timeout: 180_000 },
      );
      console.log(result.stdout.trim());
    } catch (error) {
      if (error instanceof Error && 'stdout' in error) console.error(error.stdout);
      throw error;
    }
  } else if (serve) {
    await Promise.race([once(process, 'SIGINT'), once(process, 'SIGTERM')]);
  } else {
    await exercise(url, barcode, code);
  }
} finally {
  await worker?.dispose();
  auth.close();
  for (const socket of sockets) await socket.stop();
  for (const db of databases) await db.close();
}
