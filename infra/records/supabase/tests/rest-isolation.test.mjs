// Run against infra/records/compose.yaml with its default loopback binding.
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { request } from 'node:http'
import { test } from 'node:test'
import { isDeepStrictEqual } from 'node:util'

// No redirects, environment proxies, cookies, external credentials or response logging.
function local(method, path, token, body, profile) {
  const headers = { apikey: 'local-records-only' }
  if (token) headers.authorization = 'Bearer ' + token
  if (body) headers['content-type'] = 'application/json'
  if (profile) headers[method === 'GET' ? 'accept-profile' : 'content-profile'] = profile
  return new Promise((resolve, reject) => {
    const req = request({
      hostname: '127.0.0.1', port: 55321, agent: false, method, path, headers,
      signal: AbortSignal.timeout(5000),
    }, res => {
      let raw = ''
      res.setEncoding('utf8')
      res.on('error', reject)
      res.on('data', chunk => { raw += chunk })
      res.on('end', () => {
        let json
        try { json = JSON.parse(raw) } catch { /* nginx returns HTML for denied routes */ }
        resolve({ status: res.statusCode, json })
      })
    })
    req.on('error', reject)
    req.end(body && JSON.stringify(body))
  })
}

test('raw records stay inaccessible over REST while the owner can read via RPC', async () => {
  const signup = await local('POST', '/auth/v1/signup', null, {
    email: randomUUID() + '@example.test', password: randomUUID(),
  })
  assert.equal(signup.status, 200, 'local auto-confirm signup')
  const token = signup.json?.access_token
  const user_id = signup.json?.user?.id
  assert.ok(typeof token === 'string' && token.length > 0, 'missing synthetic session')
  assert.ok(typeof user_id === 'string' && /^[0-9a-f-]{36}$/i.test(user_id), 'missing synthetic user')

  const date = '2027-01-12'
  const record = { kind: 'workout', id: randomUUID(), date, data: {
    started_at: date + 'T01:00:00Z',
    sets: [{ id: randomUUID(), exercise_id: 'fixture', name: 'fixture', kg: 1, reps: 1 }],
  } }
  const save = await local('POST', '/rest/v1/rpc/save_record_v1', token, {
    p_input: { ...record, expected_version: 0, request_id: randomUUID() },
  })
  assert.equal(save.status, 200, 'seed through save_record_v1')
  assert.equal(save.json?.version, 1)

  const receipt = () => ({ request_id: randomUUID(), payload_hash: '\\x01', result_version: 1 })
  const rows = {
    daily_metrics: { local_date: date, tz: 'UTC', metrics: {}, version: 1 },
    set_timing: { local_date: date, session_id: randomUUID(), set_id: randomUUID() },
    metric_receipts: receipt(),
    exchange_records: { local_date: date, kind: record.kind, id: randomUUID(), data: record.data, version: 1 },
    exchange_receipts: receipt(),
    erased_keys: { fingerprint: '\\x02' },
    health_records: { local_date: date, kind: 'activity', id: date, data: { steps: 1 }, version: 1 },
    workout_sets: { session_id: record.id, set_id: randomUUID(), set_order: 2 },
  }
  const read = '/rest/v1/rpc/read_records_v1'
  for (const [role, auth] of [['anon', null], ['authenticated', token]]) {
    // The gateway only forwards RPCs. Also check PostgREST itself rejects the
    // private schema, even when the path would otherwise be routable.
    for (const method of ['GET', 'POST']) {
      const url = method === 'GET' ? read + '?p_input=' + encodeURIComponent(JSON.stringify({ date })) : read
      const denied = await local(method, url, auth, method === 'POST' ? { p_input: { date } } : undefined, 'records')
      assert.equal(denied.status, 406, role + ' ' + method + ' private profile')
      assert.ok(denied.json?.code === 'PGRST106', 'expected schema rejection')
    }
    for (const [table, row] of Object.entries(rows)) {
      const path = '/rest/v1/' + table
      const owned = path + '?user_id=eq.' + user_id
      for (const profile of [undefined, 'records']) {
        for (const [method, url, body] of [
          ['GET', owned + '&select=*&limit=1'],
          ['POST', path, { user_id, ...row }],
          ['PATCH', owned, table === 'exchange_records' ? { version: 2 } : row],
          ['DELETE', owned],
        ]) {
          const response = await local(method, url, auth, body, profile)
          assert.equal(response.status, 404, [role, method, profile ?? 'default', table].join(' '))
        }
      }
    }
  }
  const result = await local('POST', read, token, { p_input: { date } })
  assert.equal(result.status, 200, 'owner read_records_v1')
  assert.ok(isDeepStrictEqual(result.json, { records: [{ ...record, version: 1 }] }),
    'owner must read exactly the unchanged synthetic workout')
})
