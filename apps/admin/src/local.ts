import { serve } from '@hono/node-server';
import { readFile } from 'node:fs/promises';
import { createDemoStore } from '../data/store.js';
import { createApp } from './app.js';
import { createDemoAuth } from './local-auth.js';

if (process.env.NODE_ENV === 'production') {
  throw new Error('로컬 관리자 데모는 개발 환경에서만 실행됩니다.');
}

const port = Number(process.env.ADMIN_DEMO_PORT ?? '4173');
if (!Number.isInteger(port) || port < 1 || port > 65_535) {
  throw new Error('ADMIN_DEMO_PORT를 1~65535 사이의 포트로 설정해주세요.');
}
const hostname = '127.0.0.1';
const origin = new URL(`http://${hostname}:${port}`).origin;
const authenticate = createDemoAuth(process.env.ADMIN_DEMO_PASSWORD);
const store = await createDemoStore();

const mime = new Map([
  ['html', 'text/html; charset=utf-8'],
  ['css', 'text/css; charset=utf-8'],
  ['js', 'text/javascript; charset=utf-8'],
  ['svg', 'image/svg+xml'],
  ['png', 'image/png'],
  ['woff2', 'font/woff2'],
  ['ico', 'image/x-icon'],
]);

const app = createApp({
  origin,
  demo: true,
  authenticate,
  challenge: 'Basic realm="Gains & Guide Admin Demo", charset="UTF-8"',
  store,
  assets: {
    async fetch(request) {
      const path = new URL(request.url).pathname;
      const name = path === '/' ? 'index.html' : path.slice(1);
      const extension = /^[a-zA-Z0-9_-]+\.([a-z0-9]+)$/.exec(name)?.[1];
      const type = extension && mime.get(extension);
      if (!type) return new Response(null, { status: 404 });
      try {
        const data = await readFile(new URL(`../ui/${name}`, import.meta.url));
        return new Response(request.method === 'HEAD' ? null : new Uint8Array(data), {
          headers: { 'Content-Type': type },
        });
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code === 'ENOENT') return new Response(null, { status: 404 });
        throw error;
      }
    },
  },
});

serve({ fetch: app.fetch, hostname, port }, () => {
  console.log(`Gains & Guide 관리자 데모 ${origin}`);
});
