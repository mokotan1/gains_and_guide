import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { createTestDatabase, load } from './database.mjs'

test('health exports, single erase, erase-all and closure use the same owner', async t => {
  const { db, alice, bob } = await createTestDatabase(['20261223100000_record_exchange.sql'])
  t.after(() => db.close())
  await db.exec('create table auth.sessions(id uuid primary key, user_id uuid references auth.users on delete cascade, created_at timestamptz, not_after timestamptz)')
  for (const file of ['150000_export_account_records','150100_confirm_owner','150200_block_replay',
    '150300_erase_records','150400_close_account','160000_health_records','160100_health_lifecycle']) {
    await db.exec(load('infra/records/supabase/migrations/20261230' + file + '.sql'))
  }
  const session = randomUUID()
  await db.query('insert into auth.sessions values ($1,$2,now(),null)',[session,alice])
  await db.exec('set role authenticated')
  const signin = sub => db.query("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({sub,session_id:session})])
  const call = async (name,input) => (await db.query('select public.'+name+'_v1($1::jsonb) result',[input])).rows[0].result
  const snapshot = async account_id => (await call('export_account_records',{account_id})).health
  const save = (account_id,date) => call('save_health_record',{account_id,date,id:date,consent:true,kind:'body',expected_version:0,data:{kind:'weightOnly',weight:70}})
  const erase = target => call('erase_account_records',{account_id:alice,target,action:'erase',confirm:'기록 삭제'})
  const date = '2026-12-29'
  for (const id of [bob,alice]) {
    await signin(id)
    await save(id,date)
    assert.equal((await snapshot(id)).length,1)
  }
  await assert.rejects(snapshot(bob),{code:'42501'})
  await assert.rejects(erase({kind:'body',id:date,version:2}),{code:'PT409'})
  assert.equal((await erase({kind:'body',id:date,version:1})).deleted,1)
  assert.deepEqual(await snapshot(alice),[])
  await assert.rejects(save(alice,date),{code:'PT409'})
  await save(alice,'2026-12-28')
  assert.equal((await erase('all')).deleted,1)
  await save(alice,'2026-12-27')
  await call('close_own_account',{account_id:alice,action:'close',confirm:'회원 탈퇴'})
  assert.deepEqual(await snapshot(alice),[])
  await signin(bob)
  assert.equal((await snapshot(bob)).length,1)
})
