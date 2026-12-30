import { copyFile } from 'node:fs/promises';

// Vercel receives out/ as its project root. Keep host configuration out
// of the public assets shared with the separate Cloudflare preview.
if (process.env.GG_PUBLIC_EXPORT === '1') {
  await copyFile(new URL('../vercel.json', import.meta.url), new URL('../out/vercel.json', import.meta.url));
}
