import type { NextConfig } from 'next';
import { buildApiOrigin, buildTarget } from './scripts/build-target';

const target = buildTarget(process.env);
const origin = buildApiOrigin(process.env);
const config: NextConfig = {
  env: {
    NEXT_PUBLIC_RECORDS_TARGET: target === 'personal' && origin ? 'worker' : target,
    NEXT_PUBLIC_GG_API_ORIGIN: origin,
  },
  ...(process.env.GG_PUBLIC_EXPORT === '1'
    ? { output: 'export' as const, images: { unoptimized: true } }
    : {}),
  devIndicators: false,
  poweredByHeader: false,
};

export default config;
