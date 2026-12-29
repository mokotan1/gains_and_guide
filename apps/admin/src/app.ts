import { Hono } from 'hono';
import { bodyLimit } from 'hono/body-limit';
import type { Action, AdminStore, Snapshot } from '../contract.js';

type Options = {
  origin: string;
  authenticate(request: Request): Promise<string | null>;
  challenge?: string;
  store?: AdminStore;
  assets?: { fetch(request: Request): Promise<Response> };
  demo: boolean;
};

const validId = (value: unknown): value is string =>
  typeof value === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(value);

function parseAction(input: unknown): Action | null {
  if (!input || typeof input !== 'object' || Array.isArray(input)) return null;
  const { kind, id, title, body, published } = input as Record<string, unknown>;
  const keys = Object.keys(input);
  if (kind === 'notice') {
    if (keys.some((key) => !['kind', 'id', 'title', 'body', 'published'].includes(key))) return null;
    if (id !== undefined && !validId(id)) return null;
    if (typeof title !== 'string' || title.length > 100 || !title.trim()) return null;
    if (typeof body !== 'string' || body.length > 3000 || !body.trim()) return null;
    if (typeof published !== 'boolean') return null;
    return { kind, id, title: title.trim(), body: body.trim(), published };
  }
  if ((kind === 'suspend' || kind === 'restore' || kind === 'delete' || kind === 'resolve')
      && keys.length === 2 && validId(id)) return { kind, id };
  return null;
}

export function createApp(options: Options) {
  const app = new Hono<{ Variables: { actor: string } }>();
  const { store, assets, origin } = options;
  const snapshot = async (actor: string): Promise<Snapshot> => ({
    ...(await store!.dashboard()),
    actor,
    demo: options.demo,
  });

  app.use('*', async (c, next) => {
    const request = c.req.raw;
    if (new URL(request.url).origin !== origin) {
      c.res = c.json({ error: '허용되지 않은 주소입니다.' }, 403);
    } else {
      const actor = await options.authenticate(request);
      if (!actor) {
        if (options.challenge) c.header('WWW-Authenticate', options.challenge);
        c.res = c.json({ error: '관리자 인증이 필요합니다.' }, 401);
      } else if (!store) {
        c.res = c.json({ error: '관리자 데이터 연결이 설정되지 않았습니다.' }, 503);
      } else {
        c.set('actor', actor);
        await next();
      }
    }
    c.header('Cache-Control', 'private, no-store');
    c.header('X-Content-Type-Options', 'nosniff');
    c.header('Referrer-Policy', 'no-referrer');
    c.header('X-Robots-Tag', 'noindex, nofollow, noarchive');
    c.header('Content-Security-Policy', "default-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'");
  });

  app.get('/api/dashboard', async (c) => c.json(await snapshot(c.get('actor'))));

  app.post('/api/actions', async (c, next) => {
    if (c.req.header('Origin') !== origin) {
      return c.json({ error: '동일한 사이트에서 보낸 요청만 허용합니다.' }, 403);
    }
    if (c.req.header('Content-Type')?.split(';')[0].trim().toLowerCase() !== 'application/json') {
      return c.json({ error: 'JSON 요청만 허용합니다.' }, 415);
    }
    await next();
  }, bodyLimit({
    maxSize: 24 * 1024,
    onError: (c) => c.json({ error: '요청이 너무 큽니다.' }, 413),
  }), async (c) => {
    const action = parseAction(await c.req.json<unknown>().catch(() => null));
    if (!action) return c.json({ error: '입력 내용을 확인해주세요.' }, 400);
    const actor = c.get('actor');
    try {
      await store!.execute(action, actor);
    } catch (error) {
      if (error && typeof error === 'object' && 'status' in error) {
        if (error.status === 404) return c.json({ error: '대상을 찾을 수 없습니다.' }, 404);
        if (error.status === 409) return c.json({ error: '현재 상태에서 처리할 수 없습니다.' }, 409);
      }
      throw error;
    }
    return c.json(await snapshot(actor));
  });

  app.on(['GET', 'HEAD'], '*', (c) => {
    if (c.req.path === '/api' || c.req.path.startsWith('/api/')) return c.notFound();
    if (!assets) return c.json({ error: '관리자 페이지 연결이 설정되지 않았습니다.' }, 503);
    return assets.fetch(c.req.raw);
  });

  app.notFound((c) => c.json({ error: '요청한 경로를 찾을 수 없습니다.' }, 404));
  app.onError((_error, c) => c.json({ error: '요청을 처리하지 못했습니다.' }, 500));
  return app;
}
