import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { createTestDatabase, load } from './database.mjs'

for (const full of [false, true]) test('erase only confirmed owner records, optional tables=' + full, async t => {
  const { db, alice, bob } = await createTestDatabase([
    ...(full ? ['20261223090000_record_metrics.sql'] : []),
    '20261223100000_record_exchange.sql',
    '20261223101000_records_rest.sql',
  ])
  t.after(() => db.close())
  await db.exec(`
    create table auth.sessions(id uuid primary key, user_id uuid references auth.users on delete cascade,
      created_at timestamptz, not_after timestamptz);
    insert into records.exchange_records
      select id, 'food','same','2026-12-30',2,'{}' from auth.users;
    insert into records.exchange_records
      select id, 'workout','same','2026-12-30',1,'{}' from auth.users;
    insert into records.exchange_receipts
      select id,gen_random_uuid(),'abc',1 from auth.users;
  `)
  if (full) await db.exec(`
    create table public.workout_history(user_id text, client_row_key text);
    insert into public.workout_history select id::text,'legacy' from auth.users;
    insert into records.daily_metrics select id,'2026-12-30','UTC','{}',1 from auth.users;
    insert into records.set_timing(user_id,local_date,session_id,set_id)
      select id,'2026-12-30',gen_random_uuid(),gen_random_uuid() from auth.users;
    insert into records.metric_receipts select id,gen_random_uuid(),'abc',1 from auth.users;
  `)
  for (const file of ['20261230150100_confirm_owner.sql','20261230150200_block_replay.sql',
    '20261230150300_erase_records.sql']) await db.exec(load('infra/records/supabase/migrations/' + file))
  const session = randomUUID()
  await db.query('insert into auth.sessions values ($1,$2,now(),null)', [session,alice])
  await db.query("select set_config('request.jwt.claims',$1,false)",
    [JSON.stringify({sub:alice, session_id:session, role:'authenticated'})])
  const erase = async (target, changes = {}) => {
    const input = {account_id:alice, action:'erase', confirm:'기록 삭제', target, ...changes}
    return (await db.query('select public.erase_account_records_v1($1::jsonb) as result',
      [JSON.stringify(input)])).rows[0].result
  }
  await db.exec('set role anon')
  await assert.rejects(erase('all'), {code:'42501'})
  await db.exec('set role authenticated')
  await assert.rejects(erase('all',{account_id:bob}))
  await assert.rejects(erase('all',{confirm:'wrong'}))
  await assert.rejects(erase('all',{other:true}))
  const single = {kind:'food',id:'same',version:2}
  for (const malformed of [null,undefined,false,'',{}, {...single,id:3}, {...single,version:'2'}, {...single,user_id:bob}])
    await assert.rejects(erase(malformed),{code:'22023'})
  await assert.rejects(erase({...single,version:1}), {code:'PT409'})
  assert.deepEqual(await erase(single), {deleted:1})
  await assert.rejects(erase(single), {code:'PT409'})
  assert.deepEqual(await erase('all'), {deleted:full ? 4 : 1})
  assert.deepEqual(await erase('all'), {deleted:0})
  await db.exec('reset role')
  for (const table of ['records.exchange_records','records.exchange_receipts',
    ...(full ? ['public.workout_history','records.daily_metrics','records.set_timing','records.metric_receipts'] : [])]) {
    const owners = (await db.query('select user_id from ' + table)).rows
    assert.deepEqual(owners.map(row => row.user_id), table === 'records.exchange_records' ? [bob,bob] : [bob])
  }
  assert.equal((await db.query('select id from auth.users')).rows.length, 2)
})
