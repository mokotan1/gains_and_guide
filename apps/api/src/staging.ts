import { importSPKI, jwtVerify } from 'jose';
import api, { createApp } from './worker.js';
import { ApiError } from './contract.js';
import type { RecordsEnv } from './records.js';
import type { CatalogEnv } from './catalog/index.js';
import { browserOrigin, type RecordsAuthEnv } from './identity.js';

type StagingAuth = RecordsAuthEnv & { STAGING_TEST_SPKI?: string };
const fixtures = new Set(['32651337-e2c2-4fde-ab46-b88313d7dc01', 'e6dc30bb-42c2-4a2b-80ad-8dbdfea5bde0']);

// The synthetic deployment accepts only short-lived, signed fixture identities.
// Signing keys and token issuance stay outside the Worker.
export async function fixtureSubject(request: Request, env: StagingAuth) {
  try {
    const bearer = /^Bearer ([^\s,]+)$/i.exec(request.headers.get('authorization') ?? '');
    if (!bearer || !env.STAGING_TEST_SPKI || env.RECORDS_AUTH_URL) throw Error();
    const key = await importSPKI(env.STAGING_TEST_SPKI, 'ES256');
    const { payload } = await jwtVerify(bearer[1], key, {
      issuer: 'gg-staging-fixture', audience: new URL(request.url).origin,
      algorithms: ['ES256'], requiredClaims: ['exp', 'iat', 'sub'], maxTokenAge: '10m',
    });
    if (payload.sub && fixtures.has(payload.sub)) return payload.sub;
  } catch {
    // Collapse malformed, invalid and expired keys into one response.
  }
  throw new ApiError(401, 'Sign in required');
}
const syntheticApi = createApp(fixtureSubject, true);

// An empty staging deployment must serve no data and make no external calls.
export default {
  async fetch(request: Request, env: RecordsEnv & CatalogEnv & StagingAuth) {
    const synthetic = !!env.STAGING_TEST_SPKI;
    const configured = {
      foods: !!env.FOODS_DB?.connectionString,
      records: !!env.RECORDS_DB?.connectionString,
      auth: synthetic !== !!env.RECORDS_AUTH_URL,
      web: !!browserOrigin(env),
    };
    const complete = Object.values(configured).every(Boolean);
    const path = new URL(request.url).pathname;
    const headers = { 'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff' };
    if (request.method === 'GET' && path === '/') {
      return Response.json({
        environment: 'staging',
        status: complete ? 'configured' : 'waiting_for_bindings',
        ...(synthetic && complete ? { identity: 'synthetic' } : {}),
        configured,
      }, { headers });
    }
    if (!complete) {
      return Response.json({ error: 'staging_unavailable' }, { status: 503, headers });
    }
    if (synthetic) {
      if (path.startsWith('/auth/') || path.endsWith('/foods/search')) {
        return Response.json({ error: 'synthetic_only' }, { status: 503, headers });
      }
      return syntheticApi.fetch(request, env);
    }
    return api.fetch(request, env);
  },
};
