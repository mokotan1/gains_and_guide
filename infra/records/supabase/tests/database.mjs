// A fresh, in-memory database for each records suite. No remote connection.
import { randomUUID } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'

const root = new URL('../../../../', import.meta.url)
export const requireTest = createRequire(new URL('build/records-test/package.json', root))
export const load = file => readFileSync(new URL(file, root), 'utf8')
const { PGlite } = requireTest('@electric-sql/pglite')

export async function createTestDatabase(files) {
  const db = new PGlite()
  const alice = randomUUID()
  const bob = randomUUID()
  const signIn = id => db.query("select set_config('request.jwt.claims',$1,false)", [JSON.stringify({sub:id})])
  try {
    await db.exec(`
      create role anon;
      create role authenticated;
      create schema auth;
      create table auth.users(id uuid primary key);
      grant usage on schema auth to authenticated;
    `)
    await db.query('insert into auth.users values ($1), ($2)', [alice, bob])
    await db.exec(load('infra/records/local/claims.sql'))
    for (const file of files) await db.exec(load('infra/records/supabase/migrations/' + file))
    return { db, alice, bob, signIn }
  } catch (error) {
    await db.close()
    throw error
  }
}
