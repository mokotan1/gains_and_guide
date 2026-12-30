import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { PGlite } from '@electric-sql/pglite';

test('managed owner bootstraps two databases without cross-service access', async () => {
  const setup = new PGlite();
  const sql = (name: string) => readFile(new URL('../../../infra/' + name, import.meta.url), 'utf8');
  const policy = await sql('worker/staging-access.sql');
  const data = await (async () => {
    try {
      await setup.exec('create role gg_owner login createrole createdb');
      await setup.exec('create database gg_records owner gg_owner');
      await setup.exec('create database gg_foods owner gg_owner');
      await assert.rejects(setup.exec(policy), /Expected the two staging databases/);
      await setup.exec('rollback');
      return await setup.dumpDataDir();
    } finally { await setup.close(); }
  })();
  const db = new PGlite({ database: 'gg_records', loadDataDir: data });
  try {
    await db.exec('set session authorization gg_owner');
    await db.exec(await sql('records/worker/bootstrap.sql'));
    await db.exec('set role records_auth; create table auth.users(id uuid primary key); reset role');
    await db.exec('create table public.sample(owner_id uuid references auth.users(id))');
    await db.exec('create role foods_worker login');
    await db.exec(policy);
    const access = await db.query(`select rolname,
        has_database_privilege(rolname,'gg_records','CONNECT') as records,
        has_database_privilege(rolname,'gg_foods','CONNECT') as foods
      from pg_roles where rolname in ('foods_worker','records_worker','records_auth') order by rolname`);
    assert.deepEqual(access.rows, [
      { rolname: 'foods_worker', records: false, foods: true },
      { rolname: 'records_auth', records: true, foods: false },
      { rolname: 'records_worker', records: true, foods: false },
    ]);
    await db.exec('grant connect on database gg_records to foods_worker');
    await assert.rejects(db.exec(policy), /Unexpected staging role/);
  } finally { await db.close(); }
});
