import assert from 'node:assert/strict';
import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { ApiError } from '../src/contract.js';
import { recordsRoutes } from '../src/records.js';
import { createRecordsFixture, recordsConnection, recordsAlice, recordsBob } from './records-database.js';

test('records RPCs preserve versions, rollbacks and account isolation', async t => {
  const { db, open } = await createRecordsFixture();
  let connect = open;
  t.after(() => db.close());
  let opens = 0;
  const app = recordsRoutes(async () => {
    opens++;
    return connect();
  }, async request => {
    const token = request.headers.get('Authorization');
    if (token === 'Bearer alice') return recordsAlice;
    if (token === 'Bearer bob') return recordsBob;
    throw new ApiError(401, 'Invalid records token');
  });
  const call = async (path: string, input: unknown, account?: 'alice' | 'bob') => {
    const response = await app.request(path.startsWith('/') ? path : '/rest/v1/rpc/' + path, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(account ? { Authorization: 'Bearer ' + account } : {}),
      },
      body: JSON.stringify({ p_input: input }),
    }, { RECORDS_DB: { connectionString: 'synthetic' } });
    return { status: response.status, body: await response.json() };
  };
  const expectError = async (result: ReturnType<typeof call>, status: number, code: string, message: string) => {
    assert.deepEqual(await result, { status, body: { code, message, details: null, hint: null } });
  };
  const date = '2027-01-12';
  const goal = {
    request_id: '32651337-e2c2-4fde-ab46-b88313d7dc01',
    expected_version: 0,
    kind: 'goal',
    id: 'goal',
    date: '1970-01-01',
    data: { mode: 'expenditureMinusDeficit', factor: 1.3, deficit: 300 },
  };
  const edit = {
    ...goal,
    request_id: 'e6dc30bb-42c2-4a2b-80ad-8dbdfea5bde0',
    expected_version: 1,
    data: { ...goal.data, deficit: 400 },
  };
  const read = (account: 'alice' | 'bob') => call('/v1/records/read', { date }, account);
  await expectError(call('read_records_v1', { date }), 401, 'PGRST301', 'Invalid records token');
  assert.equal(opens, 0);
  await assert.rejects(db.query('select * from records.exchange_records'), /permission denied/);
  await assert.rejects(db.query('select * from auth.users'), /permission denied/);
  assert.deepEqual(await call('/v1/records/save', goal, 'alice'), { status: 200, body: { version: 1 } });
  assert.deepEqual(await call('save_record_v1', goal, 'alice'), { status: 200, body: { version: 1 } });
  await expectError(call('save_record_v1', { ...edit, request_id: goal.request_id }, 'alice'),
    409, 'PT409', 'request_conflict');
  await expectError(call('save_record_v1', { ...edit, expected_version: 0 }, 'alice'),
    409, 'PT409', 'version_conflict');
  assert.deepEqual(await call('save_record_v1', edit, 'alice'), { status: 200, body: { version: 2 } });
  assert.deepEqual(await read('bob'), { status: 200, body: { records: [] } });
  await expectError(call('save_record_v1', edit, 'bob'), 409, 'PT409', 'version_conflict');
  await expectError(call('save_record_v1', { ...goal, user_id: recordsAlice }, 'bob'),
    400, '22023', 'invalid_record');
  assert.deepEqual(await call('save_record_v1', goal, 'bob'), { status: 200, body: { version: 1 } });
  assert.deepEqual(await read('alice'), {
    status: 200,
    body: { records: [{ kind: 'goal', id: 'goal', date: goal.date, version: 2, data: edit.data }] },
  });

  const fixtures = new URL('../../../shared/fixtures/record-metrics-v1.json', import.meta.url);
  const [createMetrics, editMetrics] = JSON.parse(await readFile(fixtures, 'utf8')).map(
    (fixture: { p_input: { sets: object[] } }) => fixture.p_input,
  );
  const readMetrics = { from: date, until: '2027-01-13' };
  const saveMetrics = (input: unknown, account: 'alice' | 'bob' = 'alice') =>
    call('save_metrics_v1', input, account);
  assert.deepEqual(await saveMetrics(createMetrics), {
    status: 200, body: { local_date: date, version: 1, replayed: false },
  });
  assert.deepEqual(await saveMetrics(createMetrics), {
    status: 200, body: { local_date: date, version: 1, replayed: true },
  });
  const original = await call('read_metrics_v1', readMetrics, 'alice');
  assert.equal(original.status, 200);
  await expectError(saveMetrics({ ...editMetrics, sets: [...editMetrics.sets, ...editMetrics.sets] }),
    409, '23505', 'duplicate_record');
  assert.deepEqual(await call('read_metrics_v1', readMetrics, 'alice'), original);
  assert.deepEqual(await saveMetrics(editMetrics), {
    status: 200, body: { local_date: date, version: 2, replayed: false },
  });
  assert.deepEqual(await call('read_metrics_v1', readMetrics, 'bob'), { status: 200, body: [] });
  await saveMetrics(createMetrics, 'bob');
  assert.deepEqual(await call('read_metrics_v1', readMetrics, 'bob'), original);
  assert.deepEqual((await db.query(
    "select current_user, nullif(current_setting('request.jwt.claims', true), '') as claims",
  )).rows, [{ current_user: 'records_worker', claims: null }]);

  // Restore into an independent cluster. Receipts must survive along with the
  // records, otherwise an outbox retry can overwrite a later edit.
  await db.exec('reset session authorization');
  const restored = new PGlite({ loadDataDir: await db.dumpDataDir() });
  t.after(() => restored.close());
  await restored.exec('set session authorization records_worker');
  connect = recordsConnection(restored);
  assert.deepEqual(await call('save_record_v1', goal, 'alice'), { status: 200, body: { version: 1 } });
  assert.deepEqual(await read('alice'), {
    status: 200,
    body: { records: [{ kind: 'goal', id: 'goal', date: goal.date, version: 2, data: edit.data }] },
  });
  assert.deepEqual(await saveMetrics(createMetrics), {
    status: 200, body: { local_date: date, version: 1, replayed: true },
  });
  assert.deepEqual(await call('read_metrics_v1', readMetrics, 'bob'), original);
  assert.deepEqual(await read('bob'), {
    status: 200,
    body: { records: [{ kind: 'goal', id: 'goal', date: goal.date, version: 1, data: goal.data }] },
  });
});
