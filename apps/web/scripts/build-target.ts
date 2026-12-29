// This is evaluated at build time by both Next and the public asset generator.
export function buildTarget(env: Readonly<Record<string, string | undefined>>) {
  if (env.GG_PREVIEW !== undefined && env.GG_PREVIEW !== '1') {
    throw new Error('Set GG_PREVIEW=1 for preview or leave it unset.');
  }
  const preview = env.GG_PREVIEW === '1' || env.VERCEL_ENV === 'preview';
  const personal = ['dev:personal', 'build:personal'].includes(env.npm_lifecycle_event ?? '');
  if (preview && personal) throw new Error('Preview builds cannot use personal records.');
  return preview ? 'preview' : personal ? 'personal' : 'local';
}

export function buildApiOrigin(env: Readonly<Record<string, string | undefined>>) {
  const target = buildTarget(env);
  const value = env.GG_API_ORIGIN;
  if (target === 'preview' || !value) return '';
  const origin = URL.parse(value);
  const loopback = origin && ['localhost', '127.0.0.1', '[::1]'].includes(origin.hostname);
  if (
    !origin ||
    !/^https?:\/\/[^/?#@\\\s]+\/?$/i.test(value) ||
    origin.pathname !== '/' ||
    (origin.protocol !== 'https:' && !(loopback && origin.protocol === 'http:')) ||
    (target === 'local' && !loopback)
  ) throw new Error('GG_API_ORIGIN must be an HTTPS origin, or a loopback HTTP origin. Local builds require loopback.');
  return origin.origin;
}
