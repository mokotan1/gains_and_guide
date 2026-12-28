// Never accept a remote URL, password or recipient list.
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { setTimeout as wait } from 'node:timers/promises';

const api = 'http://127.0.0.1:55322';
const inbox = 'http://127.0.0.1:55323/api/v1/';
const total = Number(process.argv[2] ?? 300);
assert(Number.isInteger(total) && total > 0 && total <= 300);
const date = '2027-01-12';
async function post(path, body, jwt, expected = 200) {
  const res = await fetch(api + path, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(15000),
    headers: { 'Content-Type': 'application/json', ...(jwt ? {Authorization:'Bearer ' + jwt} : {}) },
    body: JSON.stringify(body),
  });
  const data = await res.json();
  assert.equal(res.status, expected, path + ' status=' + res.status + ' ' + (data.error_code ?? data.code ?? ''));
  return data;
}
async function mail(path) {
  const res = await fetch(inbox + path, {redirect:'error', signal:AbortSignal.timeout(8000)});
  assert.equal(res.status, 200);
  return res.json();
}
async function confirm(email) {
  for (let retry=0; retry<30; retry++) {
    const box = await mail('search?query=' + encodeURIComponent('to:' + email));
    if (box.messages?.length) {
      assert.equal(box.messages.length, 1);
      const message = await mail('message/' + box.messages[0].ID);
      assert.equal(message.To[0].Address, email);
      const link = new URL(message.HTML.match(/href="([^"]+)"/)[1].replaceAll('&amp;', '&'));
      assert.equal(link.origin, api);
      assert.equal(link.pathname, '/auth/v1/verify');
      assert.equal(link.searchParams.get('type'), 'signup');
      const result = await fetch(link, {redirect:'manual'});
      assert.equal(result.status, 303);
      const dest = new URL(result.headers.get('location'));
      assert.equal(dest.origin, 'http://127.0.0.1:3217');
      assert(new URLSearchParams(dest.hash.slice(1)).has('access_token'));
      return;
    }
    await wait(150);
  }
  throw Error('local delivery timed out');
}

const ids = new Set();
const read = token => post('/rest/v1/rpc/read_records_v1', {p_input:{date}}, token);
const save = (token,row) => post('/rest/v1/rpc/save_record_v1', {p_input:row}, token);
async function check(i) {
  const email = randomUUID() + '@example.test';
  const credentials = {email, password: randomUUID()};
  const user = await post('/auth/v1/signup', credentials);
  assert(user.id && !user.access_token && !ids.has(user.id));
  ids.add(user.id);
  const login = '/auth/v1/token?grant_type=password';
  const unconfirmed = await post(login, credentials, null, 400);
  assert.equal(unconfirmed.error_code, 'email_not_confirmed');
  await confirm(email);
  const first = await post(login, credentials);
  assert.equal(first.user.id, user.id);
  assert.deepEqual(await read(first.access_token), {records:[]});
  const data = {mode:'fixed',factor:1.3,deficit:300,fixed:1800+i};
  const goal = {request_id:randomUUID(),expected_version:0,kind:'goal',id:'goal',date:'1970-01-01',data};
  for(let j=0;j<2;j++) assert.deepEqual(await save(first.access_token, goal), {version:1});
  const logout = await fetch(api+'/auth/v1/logout?scope=local', {
    method:'POST',redirect:'error',headers:{Authorization:'Bearer '+first.access_token},
  });
  assert.equal(logout.status,204);
  const second = await post(login, credentials);
  assert.equal(second.user.id, user.id);
  const {records} = await read(second.access_token);
  assert.equal(records.length, 1);
  assert.deepEqual(records[0].data, data);
  assert.equal(records[0].version, 1);
}
for(let i=0;i<total;i+=3){
  await Promise.all(Array.from({length:Math.min(3,total-i)},(_,n)=>check(i+n)));
  if(ids.size%30===0 || ids.size===total) console.log('verified temporary inboxes:',ids.size);
}
assert.equal(ids.size,total);
