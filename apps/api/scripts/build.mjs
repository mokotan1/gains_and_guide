import { build } from 'esbuild';
import { stagingBindings } from './bindings.mjs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  cleanBuildOutputDir, getWorkerBundleDir, writeRootConfig, writeWorkerConfig,
} from '@cloudflare/build-output-utils';

const root = fileURLToPath(new URL('../', import.meta.url));
const mainModule = 'worker.mjs';
const staging = process.argv.includes('--staging');
const locked = process.argv.includes('--staging-locked');
if (locked && staging) throw new Error('Choose one staging mode');
const env = staging ? stagingBindings(process.env) : {};
await cleanBuildOutputDir(root);
await build({
  absWorkingDir: root,
  entryPoints: [staging || locked ? 'src/staging.ts' : 'src/worker.ts'],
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
    name: staging || locked ? 'gains-guide-api-staging' : 'gains-guide-api-pilot',
    env,
    compatibilityDate: '2026-06-01',
    compatibilityFlags: ['nodejs_compat'],
  },
  manifest: { type: 'complete', mainModule, modules: { [mainModule]: { type: 'esm' } } },
});
