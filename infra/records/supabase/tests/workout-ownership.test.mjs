import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'
import { createTestDatabase } from './database.mjs'

const migration = readFileSync(new URL('../migrations/20261230170000_workout_ownership.sql', import.meta.url), 'utf8')
const date = '2026-12-30'
const workout = (...ids) => ({
  started_at: date + 'T01:00:00Z',
  sets: ids.map(id => ({ id, exercise_id: 'squat', name: '스쿼트', kg: 42.5, reps: 8 })),
})

test('workout membership follows the original JSON and owner without the metrics schema', async t => {
  const { db, alice, bob, signIn } = await createTestDatabase([
    '20261223100000_record_exchange.sql', '20261223101000_records_rest.sql',
    '20261230150200_block_replay.sql',
  ])
  t.after(() => db.close())
  const seed = (id, data, kind = 'workout') => db.query(
    'insert into records.exchange_records values($1,$2,$3,$4,1,$5)', [alice, kind, id, date, data])
  const allParents = async () => (await db.query('select * from records.exchange_records order by kind,id')).rows
  const links = async () => (await db.query(
    'select user_id,session_id,set_id,set_order from records.workout_sets order by session_id,set_order')).rows
  const expected = (user_id, session_id, ...ids) => ids.map((set_id, i) =>
    ({ user_id, session_id, set_id, set_order: i + 1 }))
  const save = (id, data, expected_version = 0) => db.query('select public.save_record_v1($1)', [
    { request_id: randomUUID(), kind: 'workout', date, id, data, expected_version },
  ])
  const original = workout('z','a')
  await seed('same', original)
  await seed('meal', original, 'food')
  await seed('duplicate', workout('a','a'))
  await seed('broken', { ...original, sets: {} })
  await seed('bad-date', { ...original, started_at: '2026-02-30T01:00:00Z' })
  const before = await allParents()
  await db.exec(`
    create role service_role bypassrls;
    grant usage on schema records to service_role;
    alter default privileges in schema records grant all on tables to service_role;
    alter default privileges in schema records grant execute on functions to service_role;
  `)
  await db.exec(migration)
  assert.deepEqual(await allParents(), before)
  const aliceLinks = expected(alice, 'same', 'z','a')
  assert.deepEqual(await links(), aliceLinks)

  // Even a privileged insert must reference the correct owner and kind.
  const attach = (owner, session, kind = 'workout') => db.query(
    'insert into records.workout_sets(user_id,kind,session_id,set_id,set_order) values($1,$2,$3,$4,3)',
    [owner,kind,session,'foreign'])
  await assert.rejects(attach(bob,'same'), { code: '23503' })
  await assert.rejects(attach(alice,'meal'), { code: '23503' })
  await assert.rejects(attach(alice,'meal','food'), { code: '23514' })

  await db.exec('set role service_role')
  await assert.rejects(attach(alice,'same'), { code: '42501' })
  await assert.rejects(db.exec('select records.sync_workout_sets_v1()'), { code: '42501' })
  await db.exec('set role anon')
  await assert.rejects(links(), { code: '42501' })
  await db.exec('set role authenticated')
  await assert.rejects(db.exec('select records.sync_workout_sets_v1()'), { code: '42501' })
  assert.deepEqual(await links(), [])
  await signIn(bob)
  assert.deepEqual(await links(), [])
  await assert.rejects(attach(alice,'same'), { code: '42501' })
  await save('same', original)
  await assert.rejects(attach(bob,'same'), { code: '42501' })
  await assert.rejects(db.exec('update records.workout_sets set set_order=3'), { code: '42501' })
  await assert.rejects(db.exec('delete from records.workout_sets'), { code: '42501' })
  await save('other', workout('z'))
  assert.deepEqual(await links(), [...expected(bob,'other','z'), ...expected(bob,'same','z','a')])

  const edited = workout('a','new')
  await save('same', edited, 1)
  const bobLinks = [...expected(bob,'other','z'), ...expected(bob,'same','a','new')]
  assert.deepEqual(await links(), bobLinks)
  const read = await db.query('select public.read_records_v1($1) as payload', [{ date }])
  assert.deepEqual(read.rows[0].payload.records.find(r => r.id === 'same').data, edited)
  await assert.rejects(db.query('update records.exchange_records set data=$1 where id=$2',
    [workout('bad','bad'),'same']), { code: '22023' })
  assert.deepEqual(await links(), bobLinks)

  await signIn(alice)
  assert.deepEqual(await links(), aliceLinks)
  await save('broken', workout('fixed'), 1)
  assert.deepEqual(await links(), [...expected(alice,'broken','fixed'), ...aliceLinks])
  await db.exec('reset role')
  await db.query("delete from records.exchange_records where user_id=$1 and id='same'", [alice])
  await db.exec('set role authenticated')
  assert.deepEqual(await links(), expected(alice,'broken','fixed'))
  await db.exec('reset role')
  await db.query('delete from auth.users where id=$1', [alice])
  assert.deepEqual(await links(), bobLinks)
})
