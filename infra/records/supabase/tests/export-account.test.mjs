import { test } from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { createTestDatabase, load } from './database.mjs'

for (const optional of ['none', 'legacy', 'metrics', 'both']) {
  test('account export returns only owned rows across all dates: ' + optional, async t => {
    const metrics = optional === 'metrics' || optional === 'both'
    const legacy = optional === 'legacy' || optional === 'both'
    const { db, alice, bob, signIn } = await createTestDatabase([
      ...(metrics ? ['20261223090000_record_metrics.sql'] : []),
      '20261223100000_record_exchange.sql',
      '20261223101000_records_rest.sql',
    ])
    t.after(() => db.close())
    if (legacy) await db.exec(load('supabase/migrations/20261214135914_workout_history.sql'))
    await db.exec(load('infra/records/supabase/migrations/20261230150000_export_account_records.sql'))
    const rpc = async input => (await db.query(
      'select public.export_account_records_v1($1::jsonb) as value', [JSON.stringify(input)]
    )).rows[0].value
    const input = { account_id:alice }
    await db.exec('set role anon')
    await assert.rejects(rpc(input), {code:'42501'})
    await db.exec('set role authenticated')
    await assert.rejects(rpc(input), {code:'42501'})
    await signIn(alice)
    for (const invalid of [null, {}, {account_id:bob}, {...input,other:true}])
      await assert.rejects(rpc(invalid), {code:'42501'})
    const empty = {...input,records:[],legacy:[],metrics:[],timings:[]}
    assert.deepEqual(await rpc(input),empty)
    const [sample] = JSON.parse(load('shared/fixtures/record-metrics-v1.json'))
    for (const [owner,n] of [[alice,1],[bob,2]]) {
      await signIn(owner)
      for (const date of ['2025-01-01','2026-12-31']) {
        const record = {kind:'workout',id:date,date,expected_version:0,request_id:randomUUID(),
          data:{started_at:date+'T03:00:00Z',sets:[{id:'s',exercise_id:'test',name:'squat',kg:45+n,reps:8}]}}
        await db.query('select public.save_record_v1($1::jsonb)',[JSON.stringify(record)])
      }
      if (legacy) await db.query(
        "insert into public.workout_history(user_id,client_row_key,reps) values($1,'key',$2)",[owner,n])
      if (metrics) {
        const day = structuredClone(sample.p_input)
        day.metrics.fasting_weight_kg = 60+n
        day.sets[0].rest_seconds = 30+n
        await db.query('select api.save_metrics_v1($1::jsonb)',[JSON.stringify(day)])
      }
    }
    await signIn(alice)
    const result = await rpc(input)
    assert.deepEqual(Object.keys(result).sort(),Object.keys(empty).sort())
    assert.equal(result.account_id,alice)
    assert.deepEqual(result.records.map(r=>[r.date,r.version,r.data.sets[0].kg]),
      [['2025-01-01',1,46],['2026-12-31',1,46]])
    assert.deepEqual(result.legacy.map(r=>r.reps),legacy?[1]:[])
    assert.deepEqual(result.metrics.map(r=>r.metrics.fasting_weight_kg),metrics?[61]:[])
    assert.equal(result.timings.length,metrics?sample.p_input.sets.length:0)
    if (metrics) assert.equal(result.timings.find(r=>r.set_id===sample.p_input.sets[0].set_id).rest_seconds,31)
    assert.doesNotMatch(JSON.stringify(result),/payload_hash|request_id|access_token|refresh_token/)
  })
}
