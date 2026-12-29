import { Hono } from 'hono';
import { bodyLimit } from 'hono/body-limit';
import { anonymous, authenticate, authFeatures, type AuthEnv } from './auth.js';
import { ApiError, type Query } from './contract.js';
import { integer, jsonBody, liftInput, profileInput, seasonId, ValidationError } from './input.js';
import { connect, type Bindings, type Connection } from './postgres.js';
import { leaderboard, profile, rank, recent, records, season } from './read.js';
import { submitLift, updateProfile } from './write.js';
import { browserOrigin, identityRoutes } from './identity.js';
import { recordsRoutes, type RecordsEnv } from './records.js';
import { catalogRoutes, type CatalogEnv } from './catalog/index.js';
import { legacyRoutes } from './legacy.js';

export type Environment = {
  Bindings: AuthEnv & Bindings & RecordsEnv & CatalogEnv;
  Variables: { subject: string; db: Connection };
};

async function findSeason(db: Query, id?: string) {
  const result = await season(db, seasonId(id));
  if (!result) throw new ApiError(404, 'Season not found');
  return result;
}

export function createApp(open = connect) {
  const app = new Hono<Environment>();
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
    if (error instanceof ValidationError) return c.json({ detail: error.detail }, 422);
    if (error instanceof ApiError) return c.json({ detail: error.detail }, error.status);
    return c.json({ detail: 'API request failed' }, 500);
  });
  app.notFound(c => c.json({ detail: 'Not Found' }, 404));
  app.get('/', c => c.json({
    status: 'online', message: 'Gains & Guide API',
    features: { ...authFeatures(c.env), database: !!c.env.HYPERDRIVE?.connectionString },
  }));
  app.post('/auth/anonymous', async c => c.json(await anonymous(c.env)));
  app.route('/', identityRoutes());
  app.route('/', catalogRoutes());
  app.route('/', recordsRoutes());
  for (const path of ['/strength/*', '/competition/*']) {
    app.use(path, bodyLimit({
      maxSize: 16 * 1024, onError: c => c.json({ detail: 'Request too large' }, 413),
    }));
    app.use(path, async (c, next) => {
      c.set('subject', await authenticate(c.req.raw, c.env));
      const db = await open(c.env);
      c.set('db', db);
      try {
        await next();
      } finally {
        await db.close().catch(() => {});
      }
    });
  }
  app.route('/competition', legacyRoutes());
  app.get('/strength/seasons/current', async c => c.json({ season: await season(c.var.db) }));
  app.get('/strength/profile/me', async c => c.json({ profile: await profile(c.var.db, c.var.subject) }));
  app.put('/strength/profile/me', async c => {
    const update = profileInput(await jsonBody(c.req.raw));
    return c.json({ profile: await updateProfile(c.var.db, c.var.subject, update) });
  });
  app.post('/strength/lifts', async c => {
    const input = liftInput(await jsonBody(c.req.raw));
    const { db, subject } = c.var;
    const active = await season(db);
    if (!active) throw new ApiError(404, 'No active strength season');
    const entry = await submitLift(db, subject, active.id, input);
    return c.json({ entry, season: active, records: await records(db, subject, active.id) }, 201);
  });
  app.get('/strength/records/me', async c => {
    const { db, subject } = c.var;
    const limit = integer(c.req.query('recent_limit'), 'recent_limit', 0, 0, 20);
    const selected = await findSeason(db, c.req.query('season_id'));
    return c.json({
      season: selected, profile: await profile(db, subject),
      records: await records(db, subject, selected.id),
      recent_entries: await recent(db, subject, selected.id, limit),
    });
  });
  app.get('/strength/leaderboard', async c => {
    const limit = integer(c.req.query('limit'), 'limit', 50, 1, 100);
    const offset = integer(c.req.query('offset'), 'offset', 0, 0);
    const selected = await findSeason(c.var.db, c.req.query('season_id'));
    const board = await leaderboard(c.var.db, selected.id, limit, offset);
    return c.json({ season: selected, ...board, limit, offset });
  });
  app.get('/strength/rank/me', async c => {
    const { db, subject } = c.var;
    const selected = await findSeason(db, c.req.query('season_id'));
    return c.json({
      season: selected, ...await rank(db, subject, selected.id),
      records: await records(db, subject, selected.id),
    });
  });
  return app;
}

export default createApp();
