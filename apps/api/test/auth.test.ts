import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import test from 'node:test';
import { decodeJwt, exportJWK, generateKeyPair, SignJWT } from 'jose';
import { anonymous, authenticate, authFeatures, type AuthEnv } from '../src/auth.js';
import { ApiError } from '../src/contract.js';

const makeSecret = () => randomBytes(32).toString('hex');
const request = (authorization?: string) => new Request('https://worker.test', {
  headers: authorization === undefined ? undefined : { Authorization: authorization },
});

function apiError(status: number, detail: string) {
  return (error: unknown) => error instanceof ApiError && error.status === status && error.detail === detail;
}

test('auth features and missing credentials follow the FastAPI contract', async () => {
  const env = { AUTH_JWT_SECRET: ' ', SUPABASE_JWKS_URL: 'https://supabase.test/jwks' };
  assert.deepEqual(authFeatures(env), { auth_jwt: false, supabase_jwt: false });
  await assert.rejects(authenticate(request(), env), apiError(503, 'Competition API requires AUTH_JWT_SECRET or Supabase JWKS env'));
  await assert.rejects(anonymous(env), apiError(503, 'AUTH_JWT_SECRET is not configured on the server'));
  await assert.rejects(authenticate(request('bearer token'), { AUTH_JWT_SECRET: makeSecret() }),
    apiError(401, 'Authorization Bearer token required'));
});

test('anonymous JWTs keep the response shape, subject format and TTL', async () => {
  const env = { AUTH_JWT_SECRET: ` ${makeSecret()} ` };
  assert.deepEqual(authFeatures(env), { auth_jwt: true, supabase_jwt: false });
  const result = await anonymous(env);
  assert.equal(result.token_type, 'bearer');
  assert.match(result.subject, /^anon_[0-9a-f]{32}$/);
  const payload = decodeJwt(result.access_token);
  assert.equal(payload.typ, 'anonymous');
  assert.equal(payload.exp! - payload.iat!, 365 * 24 * 60 * 60);
  assert.equal(await authenticate(request(`Bearer  ${result.access_token}`), env), result.subject);
  await assert.rejects(authenticate(request(`Bearer ${result.access_token}`), { AUTH_JWT_SECRET: makeSecret() }),
    apiError(401, 'Invalid token'));
});

test('anonymous verification rejects expiration, wrong token type and missing claims', async () => {
  const secret = makeSecret();
  const key = new TextEncoder().encode(secret);
  const env = { AUTH_JWT_SECRET: secret };
  const now = Math.floor(Date.now() / 1000);
  const makeToken = (typ: string, exp?: number) => new SignJWT({ sub: 'anon_synthetic', typ, exp })
    .setProtectedHeader({ alg: 'HS256' }).sign(key);
  const verify = async (token: Promise<string>) => authenticate(request(`Bearer ${await token}`), env);
  await assert.rejects(verify(makeToken('anonymous', now - 1)), apiError(401, 'Token expired'));
  await assert.rejects(verify(makeToken('supabase', now + 60)), apiError(401, 'Invalid token'));
  await assert.rejects(verify(makeToken('anonymous')), apiError(401, 'Invalid token'));
  await assert.rejects(verify(Promise.resolve('bad')), apiError(401, 'Invalid token'));
});

test('Supabase verifies RS256 and ES256 using the configured JWKS, issuer and audience', async (t) => {
  const issuer = 'https://supabase.test/auth/v1';
  const url = `${issuer}/.well-known/jwks.json`;
  const env: AuthEnv = { SUPABASE_JWKS_URL: ` ${url} `, SUPABASE_JWT_ISS: ` ${issuer} ` };
  const rsa = await generateKeyPair('RS256', { extractable: true });
  const ec = await generateKeyPair('ES256', { extractable: true });
  const keys = [
    { ...await exportJWK(rsa.publicKey), kid: 'rsa', alg: 'RS256' },
    { ...await exportJWK(ec.publicKey), kid: 'ec', alg: 'ES256' },
  ];
  const fetch = t.mock.method(globalThis, 'fetch', async (input: string) => {
    assert.equal(String(input), url);
    return Response.json({ keys });
  });
  const makeToken = (kid: 'rsa' | 'ec', aud = 'authenticated', iss = issuer) =>
    new SignJWT({ sub: 'synthetic-supabase-user', iss, aud })
      .setProtectedHeader({ alg: kid === 'rsa' ? 'RS256' : 'ES256', kid })
      .setExpirationTime('5m')
      .sign(kid === 'rsa' ? rsa.privateKey : ec.privateKey);
  const verify = async (token: Promise<string>, authEnv = env) => authenticate(request(`Bearer ${await token}`), authEnv);
  assert.deepEqual(authFeatures(env), { auth_jwt: false, supabase_jwt: true });
  assert.equal(await verify(makeToken('rsa')), 'synthetic-supabase-user');
  assert.equal(await verify(makeToken('ec', 'pilot'), { ...env, SUPABASE_JWT_AUD: ' pilot ' }), 'synthetic-supabase-user');
  await assert.rejects(verify(makeToken('rsa', 'other')), apiError(401, 'Invalid token'));
  await assert.rejects(verify(makeToken('ec', 'authenticated', 'https://wrong.test')), apiError(401, 'Invalid token'));
  await assert.rejects(verify(new SignJWT({ sub: 'demo', iss: issuer, aud: 'authenticated' })
    .setProtectedHeader({ alg: 'RS256', kid: 'rsa' }).sign(rsa.privateKey)), apiError(401, 'Invalid token'));

  const requests = fetch.mock.callCount();
  const hybridEnv = { ...env, AUTH_JWT_SECRET: makeSecret() };
  const local = await anonymous(hybridEnv);
  assert.equal(await verify(Promise.resolve(local.access_token), hybridEnv), local.subject);
  assert.equal(fetch.mock.callCount(), requests);

  fetch.mock.mockImplementationOnce(async () => new Response(null, { status: 503 }));
  await assert.rejects(verify(makeToken('rsa'), hybridEnv), apiError(401, 'Invalid token'));
});
