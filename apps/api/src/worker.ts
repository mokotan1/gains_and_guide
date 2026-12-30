import { Hono } from 'hono';
import { ApiError } from './contract.js';
import { browserOrigin, identityRoutes, recordSubject } from './identity.js';
import { recordsRoutes, type RecordsEnv } from './records.js';
import { catalogRoutes, type CatalogEnv } from './catalog/index.js';

export function createApp(identify = recordSubject, catalogOnly = false) {
  const app = new Hono<{ Bindings: RecordsEnv & CatalogEnv }>();
  app.use('*', async (c, next) => {
    const origin = c.req.header('Origin');
    const allowed = origin && origin === browserOrigin(c.env);
    if (origin && !allowed && !['GET', 'HEAD'].includes(c.req.method)) return c.body(null, 403);
    if (c.req.method === 'OPTIONS' && allowed) {
      c.res = new Response(null, { status: 204 });
      c.header('Access-Control-Allow-Methods', 'GET, POST, PUT, OPTIONS');
      c.header('Access-Control-Allow-Headers', 'apikey, authorization, content-type, x-client-info, x-supabase-api-version, accept-profile, content-profile, prefer, range, x-supabase-client-platform, x-supabase-client-version');
    } else {
      await next();
    }
    if (allowed) c.header('Access-Control-Allow-Origin', origin);
    c.header('Vary', 'Origin', { append: true });
    c.header('Cache-Control', 'private, no-store');
    c.header('X-Content-Type-Options', 'nosniff');
  });
  app.onError((error, c) => {
    if (error instanceof ApiError) return c.json({ detail: error.detail }, error.status);
    return c.json({ detail: 'API request failed' }, 500);
  });
  app.notFound(c => c.json({ detail: 'Not Found' }, 404));
  app.get('/', c => c.json({
    status: 'online', message: 'Gains & Guide API',
    configured: {
      foods: !!c.env.FOODS_DB?.connectionString,
      records: !!c.env.RECORDS_DB?.connectionString,
      auth: !!c.env.RECORDS_AUTH_URL,
    },
  }));
  app.route('/', identityRoutes());
  app.route('/', catalogRoutes(undefined, catalogOnly));
  app.route('/', recordsRoutes(undefined, identify));
  return app;
}

export default createApp();
