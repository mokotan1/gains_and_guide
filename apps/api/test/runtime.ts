import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { getWorkerConfigPath, getWorkerBundleDir } from '@cloudflare/build-output-utils';
import { Miniflare } from 'miniflare';
const root = fileURLToPath(new URL('../', import.meta.url));
const config = JSON.parse(await readFile(getWorkerConfigPath(root), 'utf8'));

export async function startWorker(databases: Record<string, string>, bindings: Record<string, string>, port = 0, fixture?: string) {
  const modulesRoot = getWorkerBundleDir(root);
  const mainModule: string = config.manifest.mainModule;
  const contents = fixture ?? await readFile(join(modulesRoot, mainModule), 'utf8');
  return new Miniflare({
    host: '127.0.0.1', port, enableDevRegistry: false, telemetry: { enabled: false },
    workers: [{
      config: {
        name: config.name,
        compatibilityDate: config.compatibilityDate,
        compatibilityFlags: config.compatibilityFlags,
        manifest: { mainModule, modulesRoot, modules: { [mainModule]: { type: 'esm', contents } } },
        env: {
          ...Object.fromEntries(Object.entries(bindings).map(([name, value]) => [name, { type: 'text', value }])),
          ...Object.fromEntries(Object.entries(databases).map(([id, connectionString]) =>
            [id, { type: 'hyperdrive', id, dev: { connectionString } }])),
        },
      },
    }],
  });
}
