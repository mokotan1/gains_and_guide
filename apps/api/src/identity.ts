import { Hono } from 'hono';
import { bodyLimit } from 'hono/body-limit';
import { ApiError } from './contract.js';

export type RecordsAuthEnv = {
  RECORDS_AUTH_URL?: string;
  WEB_ORIGIN?: string;
};

function safeURL(value?: string) {
  if (!value || !URL.canParse(value)) return;
  const url = new URL(value);
  if (url.username || url.password) return;
  if (url.protocol === 'https:' || (url.protocol === 'http:' && url.hostname === '127.0.0.1')) return url;
}

export function browserOrigin(env: RecordsAuthEnv) {
  const url = safeURL(env.WEB_ORIGIN);
  return url && url.href === url.origin + '/' ? url.origin : undefined;
}

function appDestination(value: string, env: RecordsAuthEnv) {
  const url = safeURL(value);
  if (url && url.origin === browserOrigin(env)) return true;
  return value.split(/[?#]/, 1)[0] === 'com.gainsandguide.records://auth/callback';
}

const providers = new Set(['https://accounts.google.com', 'https://kauth.kakao.com', 'https://nid.naver.com']);
const unavailable = () => new ApiError(503, 'Identity service unavailable');
const unauthorized = () => new ApiError(401, 'Sign in required');

async function upstream(env: RecordsAuthEnv, path: string, init: RequestInit) {
  const base = safeURL(env.RECORDS_AUTH_URL);
  if (!base || base.search || base.hash || !['/', '/auth/v1', '/auth/v1/'].includes(base.pathname)) {
    throw unavailable();
  }
  try {
    return await fetch(base.href.replace(/\/$/, '') + path, {
      ...init, redirect: 'manual', signal: AbortSignal.timeout(12_000),
    });
  } catch {
    throw unavailable();
  }
}

function bearer(request: Request) {
  const value = request.headers.get('Authorization');
  if (!value || !/^Bearer [^\s,]+$/i.test(value) || value === 'Bearer worker-client') throw unauthorized();
  return value;
}

// Only the configured identity service can map a session to a records owner.
// Never use a caller-supplied UUID, decoded JWT claims or the competition token.
export async function recordSubject(request: Request, env: RecordsAuthEnv): Promise<string> {
  const res = await upstream(env, '/user', { headers: { authorization: bearer(request) } });
  if ([400, 401, 403, 404].includes(res.status)) throw unauthorized();
  if (!res.ok) throw unavailable();
  const user = await res.json().catch(() => null) as Record<string, unknown> | null;
  if (!user || typeof user.id !== 'string' || user.role !== 'authenticated' || user.is_anonymous
      || !/^[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12}$/i.test(user.id)) throw unauthorized();
  return user.id;
}

const paths = new Set([
  'GET /settings', 'GET /authorize', 'GET /callback', 'GET /verify', 'POST /verify',
  'GET /user', 'PUT /user', 'POST /logout', 'POST /signup', 'POST /token',
  'POST /recover', 'POST /resend', 'POST /otp',
]);

export function identityRoutes() {
  const app = new Hono<{ Bindings: RecordsAuthEnv }>();
  app.use('/auth/v1/*', bodyLimit({ maxSize: 64 * 1024 }));
  app.all('/auth/v1/*', async c => {
    const incoming = new URL(c.req.url);
    const path = incoming.pathname.slice('/auth/v1'.length);
    if (!paths.has(c.req.method + ' ' + path)) return c.notFound();
    const params = incoming.searchParams;
    const redirects = params.getAll('redirect_to');
    if (redirects.length > 1 || redirects.some(value => !appDestination(value, c.env))) {
      throw new ApiError(400, 'Unknown redirect destination');
    }
    if (path === '/token' && (params.getAll('grant_type').length !== 1 ||
        !['password', 'refresh_token', 'pkce', 'id_token'].includes(params.get('grant_type')!))) {
      throw new ApiError(400, 'Unsupported grant');
    }
    const headers = new Headers();
    for (const name of ['content-type', 'x-supabase-api-version']) {
      const value = c.req.header(name);
      if (value) headers.set(name, value);
    }
    if (path === '/user' || path === '/logout') headers.set('authorization', bearer(c.req.raw));
    const response = await upstream(c.env, path + incoming.search, {
      method: c.req.method, headers, body: c.req.method === 'GET' ? undefined : await c.req.arrayBuffer(),
    });
    const outgoing = new Headers();
    const type = response.headers.get('content-type');
    if (type) outgoing.set('Content-Type', type);
    const location = response.headers.get('location');
    if (location) {
      const target = safeURL(location);
      const social = path === '/authorize' && target && providers.has(target.origin);
      if (!social && !appDestination(location, c.env)) throw unavailable();
      outgoing.set('Location', location);
    }
    return new Response(response.body, { status: response.status, headers: outgoing });
  });
  return app;
}
