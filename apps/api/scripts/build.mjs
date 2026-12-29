import { build } from 'esbuild';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  cleanBuildOutputDir, getWorkerBundleDir, writeRootConfig, writeWorkerConfig,
} from '@cloudflare/build-output-utils';

const root = fileURLToPath(new URL('../', import.meta.url));
const mainModule = 'worker.mjs';
await cleanBuildOutputDir(root);
await build({
  absWorkingDir: root,
  entryPoints: ['src/worker.ts'],
  outfile: join(getWorkerBundleDir(root), mainModule),
  platform: 'node',
  conditions: ['workerd', 'worker'],
  external: ['cloudflare:*'],
  format: 'esm',
  banner: { js: "import {createRequire} from 'node:module'; const require = createRequire('/worker.mjs');" },
  target: 'es2022',
  bundle: true,
  minify: true,
});
await writeRootConfig({ root, buildContext: { isPreview: false } });
await writeWorkerConfig({
  root,
  config: {
    name: 'gains-guide-strength-pilot',
    compatibilityDate: '2026-06-01',
    compatibilityFlags: ['nodejs_compat'],
  },
  manifest: { type: 'complete', mainModule, modules: { [mainModule]: { type: 'esm' } } },
});
