import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { createTestDatabase, load } from './database.mjs'

test('an erased workout, goal or legacy row cannot be restored by resending offline writes', async t => {
  const { db, alice, bob } = await createTestDatabase([
    '20261223100000_record_exchange.sql',
    '20261223101000_records_rest.sql',
  ])
  t.after(() => db.close())
  await db.exec(`create table auth.sessions(id uuid primary key, user_id uuid references auth.users on delete cascade,
    created_at timestamptz, not_after timestamptz)`)
  await db.exec(load('supabase/migrations/20261214135914_workout_history.sql'))
  for (const file of [
    '20261230150000_export_account_records.sql',
    '20261230150100_confirm_owner.sql',
    '20261230150200_block_replay.sql',
    '20261230150300_erase_records.sql',
    '20261230150400_close_account.sql',
  ]) await db.exec(load('infra/records/supabase/migrations/' + file))

  const session = randomUUID()
  await db.query('insert into auth.sessions values ($1,$2,now(),null)', [session,alice])
  const login = id => db.query("select set_config('request.jwt.claims',$1,false)", [
    JSON.stringify({ sub:id, role:'authenticated', session_id:id===alice ? session : randomUUID() }),
  ])
  const rpc = async (name, input) => (await db.query(
    'select public.' + name + '($1::jsonb) as value', [JSON.stringify(input)],
  )).rows[0].value
  const snapshot = account_id => rpc('export_account_records_v1',{ account_id })
  const erase = target => rpc('erase_account_records_v1',{
    account_id:alice, action:'erase', confirm:'기록 삭제', target,
  })
  const save = row => rpc('save_record_v1', row)
  const retry = row => save({ ...row, request_id:randomUUID() })
  const legacy = id => db.query(
    "insert into public.workout_history (user_id,client_row_key,name) values ($1,'shared-key','test')", [id],
  )
  const workout = {
    request_id:randomUUID(), expected_version:0, id:'shared-id', kind:'workout', date:'2026-12-30',
    data:{started_at:'2026-12-30T01:00:00Z', sets:[{id:'s',exercise_id:'squat',name:'스쿼트',kg:25,reps:8}]},
  }
  const goal = {
    request_id:randomUUID(), expected_version:0, id:'goal', kind:'goal', date:'1970-01-01',
    data:{mode:'expenditureMinusDeficit',factor:1.3,deficit:300},
  }
  const blocked = { code:'PT409', message:'record_erased' }
  await db.exec('set role authenticated')
  await login(alice)
  await save(workout)
  await save(goal)
  await legacy(alice)
  assert.deepEqual(await erase({kind:'workout',id:workout.id,version:1}), {deleted:1})
  // A replay with the exact same request UUID may return the old idempotency
  // receipt. The actual record must remain absent under either response.
  await save(workout).catch(error => {
    assert.equal(error.code,blocked.code)
    assert.equal(error.message,blocked.message)
  })
  await assert.rejects(retry(workout), blocked)
  assert.deepEqual((await snapshot(alice)).records.map(row => row.kind), ['goal'])
  assert.deepEqual(await erase('all'), {deleted:2})
  for (const row of [goal,workout]) {
    await assert.rejects(save(row), blocked)
    await assert.rejects(retry(row), blocked)
  }
  // Different encoders can preserve different numbers of decimal places.
  const sameGoal = JSON.stringify({...goal,request_id:randomUUID()}).replace('"factor":1.3','"factor":1.30')
  await assert.rejects(db.query('select public.save_record_v1($1::jsonb)',[sameGoal]), blocked)
  await assert.rejects(legacy(alice), blocked)
  assert.deepEqual(await snapshot(alice),{account_id:alice,records:[],legacy:[],metrics:[],timings:[]})
  await retry({...goal,data:{...goal.data,deficit:250}})
  assert.equal((await snapshot(alice)).records[0].data.deficit,250)

  await login(bob)
  await save(workout)
  await save(goal)
  await legacy(bob)
  const other = await snapshot(bob)
  assert.equal(other.records.length,2)
  assert.equal(other.legacy.length,1)

  await login(alice)
  const markers = async () => {
    await db.exec('reset role')
    const {rows} = await db.query('select count(*)::int as n from records.erased_keys where user_id=$1',[alice])
    await db.exec('set role authenticated')
    return rows[0].n
  }
  assert.equal(await markers(),3)
  assert.deepEqual(await rpc('close_own_account_v1',{
    account_id:alice,action:'close',confirm:'회원 탈퇴',
  }),{closed:true})
  assert.equal(await markers(),0)
  // A previously issued token can still carry the deleted user's UUID.
  await assert.rejects(legacy(alice), {code:'42501'})
  await assert.rejects(retry(workout), error => ['23503','42501'].includes(error.code))
  await login(bob)
  assert.deepEqual(await snapshot(bob),other)
})
