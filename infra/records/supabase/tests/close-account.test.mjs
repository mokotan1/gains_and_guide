import { test } from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { createTestDatabase, load } from './database.mjs'

for (const legacy of [false, true]) {
  test('account closure is owner-only and atomic, legacy=' + legacy, async t => {
    const { db, alice, bob } = await createTestDatabase([
      '20261223090000_record_metrics.sql',
      '20261223100000_record_exchange.sql',
      '20261223101000_records_rest.sql',
    ])
    t.after(() => db.close())
    await db.exec(`
      create table auth.sessions (
        id uuid primary key, user_id uuid references auth.users on delete cascade,
        created_at timestamptz not null default now(), not_after timestamptz
      );
      create table public.synthetic_dependency (owner_id uuid references auth.users);
    `)
    if (legacy) await db.exec(load('supabase/migrations/20261214135914_workout_history.sql'))
    for (const file of ['20261230150100_confirm_owner.sql','20261230150400_close_account.sql'])
      await db.exec(load('infra/records/supabase/migrations/' + file))

    const sessions = [randomUUID(), randomUUID()]
    for (const [i,owner] of [alice,bob].entries()) {
      await db.query('insert into auth.sessions (id,user_id) values ($1,$2), ($3,$2)',
        [sessions[i], owner, randomUUID()])
      await db.query("insert into records.exchange_records values ($1,'workout','w','2026-12-30',1,'{}')", [owner])
      await db.query("insert into records.daily_metrics values ($1,'2026-12-30','Asia/Seoul','{}',1)", [owner])
      await db.query(`insert into records.set_timing(user_id,local_date,session_id,set_id)
        values ($1,'2026-12-30',$2,$3)`, [owner, randomUUID(), randomUUID()])
      for (const table of ['exchange_receipts', 'metric_receipts'])
        await db.query(`insert into records.${table} values ($1,$2,'x',1)`, [owner,randomUUID()])
      if (legacy) await db.query(
        "insert into public.workout_history (user_id,client_row_key) values ($1,'sample')", [owner])
    }
    const claims = session => db.query("select set_config('request.jwt.claims',$1,false)",
      [JSON.stringify({sub:alice,session_id:session,role:'authenticated'})])
    const input = {account_id:alice, action:'close', confirm:'회원 탈퇴'}
    const rpc = async (arg=input, schema='public') => (await db.query(
      `select ${schema}.close_own_account_v1($1::jsonb) as result`, [JSON.stringify(arg)])).rows[0].result
    async function verifyOwners(owners) {
      for (const table of ['auth.users', 'auth.sessions', 'records.exchange_records',
        'records.exchange_receipts', 'records.daily_metrics', 'records.set_timing',
        'records.metric_receipts', ...(legacy ? ['public.workout_history'] : [])]) {
        const key = table === 'auth.users' ? 'id' : 'user_id'
        const result = await db.query(`select ${key}::text as owner from ${table}`)
        const expected = table === 'auth.sessions' ? [...owners,...owners] : [...owners]
        assert.deepEqual(result.rows.map(r => r.owner).sort(), expected.sort(), table)
      }
    }
    await claims(sessions[0])
    await db.exec('set role anon')
    await assert.rejects(rpc(), {code:'42501'})
    await db.exec('set role authenticated')
    await claims(sessions[1])
    await assert.rejects(rpc())
    await claims(sessions[0])
    for (const invalid of [null, {}, {...input, account_id:bob}, {...input,action:'erase'},
      {...input,confirm:''}, {...input,other:true}]) {
      await assert.rejects(rpc(invalid))
      await assert.rejects(rpc(invalid,'records'))
    }
    await db.exec('reset role')
    await verifyOwners([alice,bob])
    await db.query('insert into public.synthetic_dependency values ($1)', [alice])
    await db.exec('set role authenticated')
    await assert.rejects(rpc(), {code:'23503'})
    await db.exec('reset role')
    await verifyOwners([alice,bob])
    await db.exec('delete from public.synthetic_dependency; set role authenticated')
    assert.deepEqual(await rpc(), {closed:true})
    await assert.rejects(rpc())
    await db.exec('reset role')
    await verifyOwners([bob])
  })
}
