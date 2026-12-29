// Disposable local PostgreSQL. All accounts and records in this test are synthetic.
import { strict as assert } from 'node:assert'
import { randomUUID } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'

const require = createRequire(new URL('../../../../build/records-test/package.json',import.meta.url))
const { PGlite } = require('@electric-sql/pglite')
const db = new PGlite()
const alice = randomUUID()
const bob = randomUUID()
const date = '2027-01-12'
const otherDate = '2027-01-13'
const as = id => db.query("select set_config('request.jwt.claim.sub',$1,false)",[id])
const rpc = async (fn,input) =>
  (await db.query('select public.' + fn + '($1::jsonb) as result',[JSON.stringify(input)])).rows[0].result
const read = (day = date) => rpc('read_records_v1',{date:day})
const save = input => rpc('save_record_v1',input)
const create = record => ({request_id:randomUUID(),expected_version:0,...record})
const stored = ({request_id,expected_version,...record}) => ({...record,version:expected_version+1})
const goal = create({kind:'goal',id:'goal',date:'1970-01-01',
  data:{mode:'expenditureMinusDeficit',factor:1.3,deficit:300}})
const set = {id:'old-1',exercise_id:'squat',name:'스쿼트',kg:0,reps:10}
const workout = create({kind:'workout',id:'legacy session',date,
  data:{started_at:'2027-01-11T15:00:00.123456Z',sets:[set,{...set,id:'old-2',kg:62.125}]}})
const food = {id:'mfds:example',name:'테스트 음식',unit:'g',basis:100,kcal:125,
  portion:180,source:'예시',nutrients:{na:0,p:2,_e:{ca:[5,4,6,10,'테스트','m']},
    _r:{kcal:[0.9,1.1],p:[0.8,1.2]},_rs:'테스트'}}
const meal = create({kind:'food',id:randomUUID(),date,data:{meal:'lunch',quantity:150,food}})
const edit = {...meal,request_id:randomUUID(),expected_version:1,data:{...meal.data,quantity:120}}
try {
  await db.exec(`
    create role anon;
    create role authenticated;
    create schema auth;
    create table auth.users(id uuid primary key);
    insert into auth.users values ('${alice}'),('${bob}');
    create function auth.uid() returns uuid language sql stable as
      $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    grant usage on schema auth to authenticated;
  `)
  const files = ['20261223100000_record_exchange.sql','20261223101000_records_rest.sql']
  if (process.argv.includes('--with-metrics')) files.unshift('20261223090000_record_metrics.sql')
  for (const file of files) {
    await db.exec(readFileSync(new URL('../migrations/'+file,import.meta.url),'utf8'))
  }
  await db.exec('set role anon')
  await assert.rejects(read,/permission denied/)
  await assert.rejects(()=>save(meal),/permission denied/)
  await db.exec('set role authenticated')
  await assert.rejects(read,/authentication_required/)
  await assert.rejects(()=>save(meal),/authentication_required/)
  await as(alice)
  assert.deepEqual(await read(),{records:[]})
  await assert.rejects(()=>rpc('read_records_v1',{date,user_id:bob}),/invalid_date/)
  await assert.rejects(()=>read('2027-02-29'))

  for (const bad of [null,{},[],{...meal,user_id:bob},{...meal,kind:'other'},
    {...meal,id:' '},{...meal,id:'a'.repeat(129)},{...meal,request_id:'bad'},
    {...meal,expected_version:0.1},{...meal,expected_version:'0'},{...meal,date:'2027-02-29'},
    {...meal,data:null},{...goal,id:'other'},{...goal,date},
    ...[{factor:1.7},{deficit:300.1},{fixed:0},{weight:60},{mode:null},{height:181}].map(diff =>
      ({...goal,data:{...goal.data,...diff}})),
    ...[{sets:[]},{sets:[set,set]},{sets:Array(501).fill(set)},{started_at:'2027-01-12'},
      {started_at:'2027-02-29T10:00:00Z'},{started_at:'2027-01-12T10:00:00+09:00'},
      ...[{id:''},{kg:-1},{kg:10.1234},{reps:0},{reps:1.5},{name:null},{gps:[]}].map(diff =>
        ({sets:[{...set,...diff}]}))].map(diff => ({...workout,data:{...workout.data,...diff}})),
    ...[{quantity:0},{quantity:'1'},{meal:'brunch'},{user_id:bob},{food:null}].map(diff =>
      ({...meal,data:{...meal.data,...diff}})),
    ...[{id:0},{unit:'kg'},{kcal:-1},{basis:0},{portion:null},{name:'x'.repeat(262144)},
      {custom:1},{barcode:'invalid'},{nutrients:{na:-1}},{nutrients:{owner:1}},
      {nutrients:{_e:{ca:[2,4,6,1,'group','l']}}},{nutrients:{_r:{kcal:[0,1]}}},
      {nutrients:{_r:{secret:[1,1]}}},{nutrients:{_rs:{user_id:bob}}}].map(diff =>
      ({...meal,data:{...meal.data,food:{...food,...diff}}})),
  ]) await assert.rejects(()=>save(bad),undefined,'unexpected acceptance: '+JSON.stringify(bad)?.slice(0,160))

  for (const row of [goal,meal,workout]) assert.deepEqual(await save(row),{version:1})
  assert.deepEqual(await read(),{records:[stored(meal),stored(goal),stored(workout)]})
  assert.deepEqual(await read(otherDate),{records:[stored(goal)]})
  await assert.rejects(()=>save({...edit,date:otherDate}),/version_conflict/)
  await assert.rejects(()=>save({...edit,expected_version:0}),/version_conflict/)
  await assert.rejects(()=>save({...edit,request_id:meal.request_id}),/request_conflict/)
  assert.deepEqual(await save(edit),{version:2})
  assert.deepEqual(await save(edit),{version:2})
  assert.deepEqual(await save(meal),{version:1})
  await assert.rejects(()=>save({...edit,request_id:randomUUID()}),/version_conflict/)
  assert.deepEqual(await read(),{records:[stored(edit),stored(goal),stored(workout)]})

  await as(bob)
  assert.deepEqual(await read(),{records:[]})
  await assert.rejects(()=>save(edit),/version_conflict/)
  await assert.rejects(()=>db.query(
    'insert into records.exchange_records values($1,$2,$3,$4,1,$5)',
    [alice,'food','forged',date,JSON.stringify(meal.data)]),/row-level security/)
  assert.equal((await db.query('select count(*)::int as n from records.exchange_receipts')).rows[0].n,0)
  assert.deepEqual(await save(meal),{version:1})
  assert.deepEqual(await read(),{records:[stored(meal)]})
  await as(alice)
  assert.deepEqual(await read(),{records:[stored(edit),stored(goal),stored(workout)]})
  assert.equal((await db.query('select count(*)::int as n from records.exchange_receipts')).rows[0].n,4)
  console.log('PASS food/workout/goal exchange, validation, daily selection, RLS, replay, rollback and conflicts')
} finally {
  await db.close()
}
