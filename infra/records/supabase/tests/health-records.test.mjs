import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createTestDatabase } from './database.mjs'

test('health records require owner consent, isolate accounts and reject erased or stale writes', async t => {
  const {db,alice,bob,signIn} = await createTestDatabase([
    '20261223100000_record_exchange.sql',
    '20261230150200_block_replay.sql',
    '20261230160000_health_records.sql',
  ])
  t.after(() => db.close())
  const date = '2026-12-29'
  const body = {
    account_id:alice, consent:true, kind:'body', id:date, date, expected_version:0,
    data:{kind:'weightOnly', weight:72.5},
  }
  const activity = {...body,kind:'activity',data:{steps:1234,sleep:430,fatigue:0}}
  const cardio = {...body,kind:'cardio',id:'ride-1',data:{activity:'자전거',minutes:10,rpe:4}}
  const raw = json => db.query('select public.save_health_record_v1($1::jsonb) as result',[json])
  const save = async input => (await raw(JSON.stringify(input))).rows[0].result
  const read = async () => (await db.query(
    'select kind,id,user_id,version,data from records.health_records order by kind,id',
  )).rows
  const denied = {code:'42501'}
  const conflict = {code:'PT409',message:'version_conflict'}
  const erased = {code:'PT409',message:'record_erased'}
  await db.exec('set role anon')
  await assert.rejects(save(body),denied)
  await db.exec('set role authenticated')
  await signIn(alice)
  for (const consent of [false,undefined,'true',null,1]) {
    await assert.rejects(save({...body,consent}),denied)
  }
  await assert.rejects(save({...body,account_id:bob}),denied)
  await assert.rejects(db.query('select records.save_health_record_v1($1::jsonb)',[
    JSON.stringify({...body,account_id:bob}),
  ]),denied)
  for (const input of [
    {...body,id:'other'}, {...body,extra:true}, {...body,kind:'other'},
    {...body,date:'2026-02-29',id:'2026-02-29'}, {...body,expected_version:'0'},
    {...body,data:{kind:'weightOnly'}}, {...body,data:{kind:'weightOnly',weight:50,muscle:55}},
    {...body,data:{kind:'bodyFatPercent',weight:70,value:100}},
    {...body,data:{kind:'heightWeight',age:18,weight:60,height:170,sex:'male'}},
    {...body,data:{kind:'fatFreeMass',weight:70,value:80}},
    {...activity,data:{steps:1.2}}, {...activity,data:{sleep:1441}}, {...activity,data:{steps:null}},
    {...activity,data:{fatigue:11}}, {...activity,data:{water:'1'}}, {...activity,data:{unknown:1}},
    {...cardio,data:{...cardio.data,route:[]}}, {...cardio,data:{activity:'run'}},
    {...cardio,data:{...cardio.data,course:42}}, {...cardio,data:{...cardio.data,heartRate:301}},
  ]) await assert.rejects(save(input),{code:'22023'})
  assert.deepEqual(await read(),[])
  for (const row of [body,activity,cardio]) assert.deepEqual(await save(row),{version:1})
  await assert.rejects(save(body),conflict)
  await assert.rejects(save({...activity,expected_version:2}),conflict)
  const moved = {...cardio,date:'2026-12-30',data:{activity:'걷기',course:'',distance:4},expected_version:1}
  assert.deepEqual(await save(moved),{version:2})
  await assert.rejects(save(moved),conflict)
  for (const sql of [
    'delete from records.health_records',
    'update records.health_records set version=10',
    'insert into records.health_records select * from records.health_records',
    'select * from records.erased_keys',
  ]) await assert.rejects(db.exec(sql),denied)
  await signIn(bob)
  assert.deepEqual(await read(),[])
  await assert.rejects(save(body),denied)
  assert.deepEqual(await save({...body,account_id:bob}),{version:1})
  await signIn(alice)
  assert.equal((await read()).length,3)
  // Simulate the privileged lifecycle delete and check the trigger independently.
  await db.exec('reset role')
  await db.query('delete from records.health_records where user_id=$1',[alice])
  await db.exec('set role authenticated')
  for (const row of [body,activity,cardio]) await assert.rejects(save(row),erased)
  await assert.rejects(raw(JSON.stringify(body).replace('72.5','72.500')),erased)
  assert.deepEqual(await read(),[])
  assert.deepEqual(await save({...body,data:{kind:'weightOnly',weight:73}}),{version:1})
  await assert.rejects(save({...body,expected_version:1}),erased)
  await db.exec('reset role')
  await db.query('delete from auth.users where id=$1',[alice])
  assert.deepEqual((await db.query('select * from records.erased_keys')).rows,[])
  await db.exec('set role authenticated')
  await assert.rejects(save(body),denied)
  await signIn(bob)
  assert.deepEqual(await read(),[{kind:'body',id:date,user_id:bob,version:1,data:body.data}])
})
