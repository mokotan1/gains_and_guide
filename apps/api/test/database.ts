import { PGlite } from '@electric-sql/pglite';
import { readFile } from 'node:fs/promises';
import type { Database, Query } from '../src/contract.js';

export async function createFixture() {
  const db = new PGlite();
  try {
    for (const file of ['001_initial.sql', '006_strength_competition.sql']) {
      const path = new URL('../../../supabase/migrations/' + file, import.meta.url);
      await db.exec(await readFile(path, 'utf8'));
    }
    await db.exec('delete from public.strength_seasons');
    await db.exec(await readFile(new URL('../../../infra/worker/competition.sql', import.meta.url), 'utf8'));
    return db;
  } catch (error) {
    await db.close();
    throw error;
  }
}

export async function testDatabase(): Promise<Database & { close(): Promise<void> }> {
  const db = await createFixture();
  return {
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
    close: () => db.close(),
  };
}
