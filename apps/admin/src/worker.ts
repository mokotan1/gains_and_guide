import { createRemoteJWKSet, jwtVerify, type JWTVerifyGetKey } from 'jose';
import type { AdminStore } from '../contract.js';
import { createApp } from './app.js';

type Environment = {
  ADMIN_ORIGIN?: string;
  ACCESS_TEAM_DOMAIN?: string;
  ACCESS_AUDIENCE?: string;
  ADMIN_EMAILS?: string;
  ADMIN_STORE?: AdminStore;
  ASSETS?: { fetch(request: Request): Promise<Response> };
};

let cachedKeys: { issuer: string; resolve: JWTVerifyGetKey } | undefined;

function resolveRemoteKeys(issuer: string): JWTVerifyGetKey {
  if (cachedKeys?.issuer !== issuer) {
    cachedKeys = {
      issuer,
      resolve: createRemoteJWKSet(new URL('/cdn-cgi/access/certs', issuer)),
    };
  }
  return cachedKeys.resolve;
}

function accessConfig(env: Environment) {
  const origin = env.ADMIN_ORIGIN;
  const issuer = env.ACCESS_TEAM_DOMAIN;
  const audience = env.ACCESS_AUDIENCE?.trim();
  const emails = new Set(env.ADMIN_EMAILS?.split(',').map((email) => email.trim().toLowerCase()).filter(Boolean));
  if (!origin || !issuer || !audience || !emails.size) return null;
  if (!/^https:\/\/[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.cloudflareaccess\.com$/.test(issuer)) return null;
  try {
    const url = new URL(origin);
    if (url.protocol !== 'https:' || url.origin !== origin) return null;
  } catch {
    return null;
  }
  return { origin, issuer, audience, emails };
}

// Serve protected assets with the ASSETS binding and assets.run_worker_first = true.
export function createWorker(getKeys: (issuer: string) => JWTVerifyGetKey = resolveRemoteKeys) {
  return {
    fetch(request: Request, env: Environment): Promise<Response> {
      const config = accessConfig(env);
      if (!config) {
        return Promise.resolve(Response.json({ error: '관리자 인증 설정을 확인해주세요.' }, {
          status: 503,
          headers: { 'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff' },
        }));
      }
      const { origin, issuer, audience, emails } = config;
      return Promise.resolve(createApp({
        origin,
        demo: false,
        store: env.ADMIN_STORE,
        assets: env.ASSETS,
        async authenticate(request) {
          const token = request.headers.get('Cf-Access-Jwt-Assertion');
          if (!token || token.length > 16_384) return null;
          try {
            const { payload } = await jwtVerify(token, getKeys(issuer), {
              issuer, audience, algorithms: ['RS256'], requiredClaims: ['exp', 'sub', 'email'],
            });
            const email = typeof payload.email === 'string' ? payload.email.toLowerCase() : '';
            return typeof payload.sub === 'string' && payload.sub && emails.has(email) ? email : null;
          } catch {
            return null;
          }
        },
      }).fetch(request));
    },
  };
}

export default createWorker();
