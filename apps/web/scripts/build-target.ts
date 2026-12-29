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
