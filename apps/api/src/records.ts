import { Hono, type Context } from 'hono';
import { bodyLimit } from 'hono/body-limit';
import { createMiddleware } from 'hono/factory';
import { ApiError } from './contract.js';
import { recordSubject, type RecordsAuthEnv } from './identity.js';
import { connect } from './postgres.js';

export type RecordsEnv = RecordsAuthEnv & { RECORDS_DB?: { connectionString: string } };

type Environment = { Bindings: RecordsEnv; Variables: { recordsSubject: string } };
type RecordsContext = Context<Environment>;

const functions = {
  read_records_v1: 'select public.read_records_v1($1::jsonb) as result',
  save_record_v1: 'select public.save_record_v1($1::jsonb) as result',
  read_metrics_v1: 'select api.read_metrics_v1($1::jsonb) as result',
  save_metrics_v1: 'select api.save_metrics_v1($1::jsonb) as result',
} as const;

const clientErrors = {
  '22003': 'invalid_request',
  '22007': 'invalid_date',
  '22008': 'invalid_date',
  '22023': 'invalid_request',
  '22P02': 'invalid_request',
  '23503': 'invalid_reference',
  '23505': 'duplicate_record',
  '23514': 'invalid_record',
  '40001': 'version_conflict',
  '42501': 'authentication_required',
  P0001: 'invalid_request',
  PT400: 'invalid_request',
  PT409: 'version_conflict',
};

const validationMessages = new Set([
  'authentication_required', 'invalid_date', 'invalid_metric', 'invalid_range',
  'invalid_record', 'invalid_request', 'invalid_set', 'request_conflict', 'version_conflict',
]);

function rpcError(c: RecordsContext, error: unknown) {
  if (error instanceof ApiError) {
    const code = error.status === 401 ? 'PGRST301' : String(error.status);
    return c.json({ code, message: error.detail, details: null, hint: null }, error.status);
  }
  if (error instanceof Error && 'code' in error && typeof error.code === 'string'
    && Object.hasOwn(clientErrors, error.code)) {
    const code = error.code as keyof typeof clientErrors;
    const message = validationMessages.has(error.message) ? error.message : clientErrors[code];
    const status = code === '42501' ? 403 : code === 'PT409' || code === '23505' || code === '23503'
      ? 409 : code === '40001' ? 500 : 400;
    return c.json({ code, message, details: null, hint: null }, status);
  }
  return c.json({ code: '500', message: 'Records request failed', details: null, hint: null }, 500);
}

export function recordsRoutes(open = connect, identify = recordSubject) {
  const app = new Hono<Environment>();
  const authenticate = createMiddleware<Environment>(async (c, next) => {
    try {
      c.set('recordsSubject', await identify(c.req.raw, c.env));
    } catch (error) {
      return rpcError(c, error);
    }
    await next();
  });
  const limit = bodyLimit({
    maxSize: 2 * 1024 * 1024,
    onError: c => c.json({
      code: '413', message: 'Request too large', details: null, hint: null,
    }, 413),
  });
  const handler = (name: keyof typeof functions) => async (c: RecordsContext) => {
    try {
      const body: unknown = await c.req.json().catch(() => {
        throw new ApiError(400, 'Invalid JSON body');
      });
      if (!body || typeof body !== 'object' || Array.isArray(body)
        || !('p_input' in body) || Object.keys(body).length !== 1) {
        throw new ApiError(400, 'Expected a p_input field');
      }
      if (!c.env.RECORDS_DB?.connectionString) {
        throw new ApiError(503, 'Records database unavailable');
      }
      const db = await open({ HYPERDRIVE: c.env.RECORDS_DB }).catch(() => {
        throw new ApiError(503, 'Records database unavailable');
      });
      try {
        const result = await db.transaction(async tx => {
          await tx.query('set local role authenticated');
          await tx.query("select set_config('request.jwt.claims', $1, true)", [
            JSON.stringify({ sub: c.var.recordsSubject }),
          ]);
          const [row] = await tx.query<{ result: object }>(functions[name], [JSON.stringify(body.p_input)]);
          return row.result;
        });
        return c.json(result);
      } finally {
        await db.close().catch(() => {});
      }
    } catch (error) {
      return rpcError(c, error);
    }
  };
  for (const name of Object.keys(functions) as (keyof typeof functions)[]) {
    app.post(`/rest/v1/rpc/${name}`, authenticate, limit, handler(name));
  }
  app.post('/v1/records/read', authenticate, limit, handler('read_records_v1'));
  app.post('/v1/records/save', authenticate, limit, handler('save_record_v1'));
  return app;
}
