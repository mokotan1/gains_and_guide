import type { NextConfig } from 'next';

// Only the two explicit personal commands opt into the hosted records project.
const personal = ['dev:personal', 'build:personal'].includes(process.env.npm_lifecycle_event ?? '');
const preview = process.env.VERCEL_ENV === 'preview';
if (preview && personal) {
  throw new Error('Preview builds cannot use personal records.');
}
const config: NextConfig = {
  env: { NEXT_PUBLIC_RECORDS_TARGET: preview ? 'preview' : personal ? 'personal' : 'local' },
  ...(process.env.GG_PUBLIC_EXPORT === '1'
    ? { output: 'export' as const, images: { unoptimized: true } }
    : {}),
  devIndicators: false,
  poweredByHeader: false,
};

export default config;
