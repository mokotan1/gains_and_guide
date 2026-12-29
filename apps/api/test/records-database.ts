import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import type { Query } from '../src/contract.js';
import type { Connection } from '../src/postgres.js';

export const recordsAlice = '32651337-e2c2-4fde-ab46-b88313d7dc01';
export const recordsBob = 'e6dc30bb-42c2-4a2b-80ad-8dbdfea5bde0';

export async function createRecordsFixture(extraUsers: string[] = []) {
  const db = new PGlite();
  const fixture = '../../../infra/records/';
  const apply = async (path: string) => db.exec(await readFile(new URL(fixture + path, import.meta.url), 'utf8'));
  try {
    await apply('worker/bootstrap.sql');
    await db.exec('set role records_auth; create table auth.users(id uuid primary key); reset role');
    await db.query('insert into auth.users values ($1), ($2)', [recordsAlice, recordsBob]);
    for (const id of extraUsers) await db.query('insert into auth.users values ($1)', [id]);
    await apply('local/claims.sql');
    for (const file of [
      '20261223090000_record_metrics.sql',
      '20261223100000_record_exchange.sql',
      '20261223101000_records_rest.sql',
    ]) {
      await apply('supabase/migrations/' + file);
    }
    await db.exec('set session authorization records_worker');
    return { db, open: recordsConnection(db) };
  } catch (error) {
    await db.close();
    throw error;
  }
}

export function recordsConnection(db: PGlite) {
  return async (): Promise<Connection> => ({
    async query<T>(sql: string, params: unknown[] = []) {
      return (await db.query<T>(sql, params)).rows;
    },
    transaction<T>(fn: (tx: Query) => Promise<T>) {
      return db.transaction(tx => fn({
        async query<R>(sql: string, params: unknown[] = []) {
          return (await tx.query<R>(sql, params)).rows;
        },
      }));
    },
    // All requests share one test session to expose role and claims leaks between calls.
    async close() {},
  });
}
