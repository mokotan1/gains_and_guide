import type { NextConfig } from 'next';
import { buildTarget } from './scripts/build-target';

const config: NextConfig = {
  env: { NEXT_PUBLIC_RECORDS_TARGET: buildTarget(process.env) },
  ...(process.env.GG_PUBLIC_EXPORT === '1'
    ? { output: 'export' as const, images: { unoptimized: true } }
    : {}),
  devIndicators: false,
  poweredByHeader: false,
};

export default config;
