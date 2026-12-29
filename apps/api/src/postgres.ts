import { Client } from 'pg';
import type { Database, Query } from './contract.js';
import { ApiError } from './contract.js';

export type Connection = Database & { close(): Promise<void> };
export type Bindings = { HYPERDRIVE?: { connectionString: string } };

// Each Worker request owns its client. Hyperdrive manages upstream pooling.
export async function connect({ HYPERDRIVE }: Bindings): Promise<Connection> {
  if (!HYPERDRIVE?.connectionString) {
    throw new ApiError(503, 'Strength API requires DATABASE_URL (Postgres pool)');
  }
  const client = new Client({
    connectionString: HYPERDRIVE.connectionString,
    connectionTimeoutMillis: 5000,
    query_timeout: 10000,
  });
  try {
    await client.connect();
  } catch {
    await client.end().catch(() => {});
    throw new ApiError(503, 'Competition database unavailable');
  }
  const query = async <T>(sql: string, params: unknown[] = []): Promise<T[]> =>
    (await client.query(sql, params)).rows as T[];
  return {
    query,
    async transaction<T>(fn: (tx: Query) => Promise<T>) {
      await client.query('BEGIN');
      try {
        const result = await fn({ query });
        await client.query('COMMIT');
        return result;
      } catch (error) {
        await client.query('ROLLBACK').catch(() => {});
        throw error;
      }
    },
    close: () => client.end(),
  };
}
