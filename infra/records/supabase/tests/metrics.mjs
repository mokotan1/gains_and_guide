// Only synthetic users. No remote client, credentials or production DB needed.
import { strict as assert } from 'node:assert'
import { createTestDatabase, load, requireTest } from './database.mjs'
const Ajv = requireTest('ajv')
const addFormats = requireTest('ajv-formats')
const [create, edit] = JSON.parse(load('shared/fixtures/record-metrics-v1.json'))
const ajv = addFormats(new Ajv({strict:true}))
const valid = ajv.compile(JSON.parse(load('shared/api-contracts/record-metrics-v1.schema.json')))
for(const request of [create,edit]) assert.ok(valid(request),JSON.stringify(valid.errors))

const { db, alice, bob, signIn } = await createTestDatabase(['20261223090000_record_metrics.sql'])
const rpc = async (fn,input) =>
  (await db.query('select api.'+fn+'($1::jsonb) as result',[JSON.stringify(input)])).rows[0].result
const save = req => rpc('save_metrics_v1', req.p_input)
const read = () => rpc('read_metrics_v1',{from:'2027-01-12',until:'2027-01-13'})
try {
  await db.exec('set role anon')
  await assert.rejects(read,/permission denied/)
  await db.exec('set role authenticated')
  await assert.rejects(()=>save(create), /authentication_required/)
  await signIn(alice)
  assert.deepEqual(await save(create),{version:1,local_date:'2027-01-12',replayed:false})
  assert.equal((await save(create)).replayed,true)
  const bad = edit.p_input
  for(const diff of [{user_id:bob},{metrics:{unexpected:0}},{metrics:{sleep_minutes:1441}},
      {metrics:{steps:-1}},{metrics:{water_ml:0.5}},{metrics:{food_complete:0}},
      {metrics:{fasting_weight_kg:0}},{sets:[{...bad.sets[0],rest_seconds:-2}]},
      {sets:[{...bad.sets[0],extra:true}]},{local_date:'2027-02-30'}]) {
    const request={p_input:{...bad,...diff}}
    assert.equal(valid(request),false,JSON.stringify(diff))
    await assert.rejects(()=>save(request))
  }
  await assert.rejects(()=>save({p_input:{...bad,tz:'Nowhere/Here'}}),/invalid_request/)
  await assert.rejects(()=>save({p_input:{...bad,expected_version:0}}),/version_conflict/)
  await assert.rejects(()=>save({p_input:{...bad,sets:[...bad.sets,...bad.sets]}}),/duplicate key/)
  await assert.rejects(()=>save({p_input:{...bad,sets:[{...bad.sets[0],ended_ms:0}]}}),/check constraint/)
  await assert.rejects(()=>save({p_input:{...bad,request_id:create.p_input.request_id}}),/request_conflict/)
  await assert.rejects(()=>rpc('read_metrics_v1',{from:'2027-01-01',until:'2027-02-02'}),/invalid_range/)
  const [old]=await read()
  assert.equal(old.version,1)
  assert.equal(old.metrics.soreness,0)
  assert.equal(old.metrics.body_fat_pct,null)
  assert.deepEqual(old.sets,create.p_input.sets)
  assert.equal((await save(edit)).version,2)
  assert.equal((await save(create)).version,1)
  assert.equal((await read())[0].sets[0].rest_seconds,90)
  await signIn(bob)
  assert.deepEqual(await read(),[])
  await assert.rejects(()=>db.query('insert into records.daily_metrics values($1, current_date, $2, $3,1)',[alice,'UTC','{}']),/row-level security/)
  assert.equal((await save(create)).version,1)
  assert.equal((await read())[0].metrics.food_complete,false)
  await signIn(alice)
  assert.equal((await read())[0].metrics.food_complete,true)
  assert.equal((await db.query('select count(*)::int as n from records.metric_receipts')).rows[0].n,2)
  console.log('PASS schema, migration, RLS, validation, rollback, versioning, replay and date bounds')
} finally { await db.close() }
