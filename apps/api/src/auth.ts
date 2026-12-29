import { createRemoteJWKSet, decodeProtectedHeader, errors, jwtVerify, SignJWT } from 'jose';
import { ApiError } from './contract.js';

export type AuthEnv = {
  AUTH_JWT_SECRET?: string;
  SUPABASE_JWKS_URL?: string;
  SUPABASE_JWT_ISS?: string;
  SUPABASE_JWT_AUD?: string;
};

const ANONYMOUS_TTL_SECONDS = 365 * 24 * 60 * 60;

function supabaseSettings(env: AuthEnv) {
  const url = env.SUPABASE_JWKS_URL?.trim();
  const issuer = env.SUPABASE_JWT_ISS?.trim();
  if (!url || !issuer) return undefined;
  return { url, issuer, audience: env.SUPABASE_JWT_AUD?.trim() || 'authenticated' };
}

export function authFeatures(env: AuthEnv): { auth_jwt: boolean; supabase_jwt: boolean } {
  return {
    auth_jwt: Boolean(env.AUTH_JWT_SECRET?.trim()),
    supabase_jwt: Boolean(supabaseSettings(env)),
  };
}

export async function authenticate(request: Request, env: AuthEnv): Promise<string> {
  const secret = env.AUTH_JWT_SECRET?.trim();
  const supabase = supabaseSettings(env);
  if (!secret && !supabase) {
    throw new ApiError(503, 'Competition API requires AUTH_JWT_SECRET or Supabase JWKS env');
  }
  const authorization = request.headers.get('Authorization') ?? '';
  if (!authorization.startsWith('Bearer ')) {
    throw new ApiError(401, 'Authorization Bearer token required');
  }
  const token = authorization.slice(7).trim();
  const currentDate = new Date();
  let anonymousAlgorithm = false;
  try {
    const { alg } = decodeProtectedHeader(token);
    if (secret && alg === 'HS256') {
      anonymousAlgorithm = true;
      const { payload } = await jwtVerify(token, new TextEncoder().encode(secret), {
        algorithms: ['HS256'],
        requiredClaims: ['sub', 'exp'],
        currentDate,
      });
      if (payload.typ === 'anonymous' && !hasAudience(payload.aud) && validSubject(payload.sub, payload.iat, currentDate)) {
        return payload.sub;
      }
    }
    if (supabase && (alg === 'RS256' || alg === 'ES256')) {
      const { payload } = await jwtVerify(token, createRemoteJWKSet(new URL(supabase.url)), {
        algorithms: ['RS256', 'ES256'],
        issuer: supabase.issuer,
        audience: supabase.audience,
        requiredClaims: ['sub', 'exp'],
        currentDate,
      });
      if (validSubject(payload.sub, payload.iat, currentDate)) return payload.sub;
    }
  } catch (error) {
    if (anonymousAlgorithm && error instanceof errors.JWTExpired) {
      throw new ApiError(401, 'Token expired');
    }
  }
  throw new ApiError(401, 'Invalid token');
}

function hasAudience(audience: string | string[] | undefined): boolean {
  return Array.isArray(audience) ? audience.length > 0 : Boolean(audience);
}

function validSubject(subject: unknown, issuedAt: number | undefined, currentDate: Date): subject is string {
  return typeof subject === 'string' && subject.length > 0
    && (issuedAt === undefined || issuedAt <= Math.floor(currentDate.getTime() / 1000));
}

export async function anonymous(env: AuthEnv): Promise<{ access_token: string; token_type: string; subject: string }> {
  const secret = env.AUTH_JWT_SECRET?.trim();
  if (!secret) throw new ApiError(503, 'AUTH_JWT_SECRET is not configured on the server');

  const subject = `anon_${crypto.randomUUID().replaceAll('-', '')}`;
  const now = Math.floor(Date.now() / 1000);
  const accessToken = await new SignJWT({ typ: 'anonymous' })
    .setProtectedHeader({ alg: 'HS256', typ: 'JWT' })
    .setSubject(subject)
    .setIssuedAt(now)
    .setExpirationTime(now + ANONYMOUS_TTL_SECONDS)
    .sign(new TextEncoder().encode(secret));

  return { access_token: accessToken, token_type: 'bearer', subject };
}
