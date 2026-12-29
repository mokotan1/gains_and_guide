import { randomBytes } from 'node:crypto';
import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { getWorkerConfigPath, getWorkerBundleDir } from '@cloudflare/build-output-utils';
import { PGLiteSocketServer } from '@electric-sql/pglite-socket';
import { Miniflare } from 'miniflare';
import { createFixture } from './database.js';

const root = fileURLToPath(new URL('../', import.meta.url));
const config = JSON.parse(await readFile(getWorkerConfigPath(root), 'utf8'));
const host = '127.0.0.1';
const secret = randomBytes(32).toString('hex');
const db = await createFixture();
const socket = new PGLiteSocketServer({ db, host, port: 0, maxConnections: 4 });
let runtime: Miniflare | undefined;
try {
  await db.exec(`insert into public.strength_seasons (slug, name, starts_at, ends_at, is_active)
    values ('pilot', '테스트 시즌', now() - interval '1 day', now() + interval '1 day', true)`);
  await socket.start();
  const modulesRoot = getWorkerBundleDir(root);
  const mainModule: string = config.manifest.mainModule;
  const contents = await readFile(join(modulesRoot, mainModule), 'utf8');
  runtime = new Miniflare({
    host, port: 0, enableDevRegistry: false, telemetry: { enabled: false },
    workers: [{
      config: {
        name: config.name,
        compatibilityDate: config.compatibilityDate,
        compatibilityFlags: config.compatibilityFlags,
        manifest: { mainModule, modulesRoot, modules: { [mainModule]: { type: 'esm', contents } } },
        env: {
          AUTH_JWT_SECRET: { type: 'text', value: secret },
          HYPERDRIVE: {
            type: 'hyperdrive', id: 'HYPERDRIVE',
            dev: { connectionString: 'postgres://postgres:pilot@' + socket.getServerConn() + '/postgres' },
          },
        },
      },
    }],
  });
  const url = await runtime.ready;
  if (url.hostname !== host) throw new Error('Pilot must use loopback');
  const repo = new URL('../../../', import.meta.url);
  try {
    const { stdout } = await promisify(execFile)(
      process.env.DART_BIN || 'dart', ['--disable-dart-dev', 'apps/api/test/flutter_pilot.dart', url.origin],
      { cwd: repo, windowsHide: true, timeout: 90_000 },
    );
    console.log(stdout.trim());
    const parity = await promisify(execFile)(
      process.env.PYTHON_BIN || 'python', ['-B', 'apps/api/test/parity.py', url.origin, socket.getServerConn()],
      {
        cwd: repo, windowsHide: true, timeout: 90_000,
        env: {
          PATH: process.env.PATH, SYSTEMROOT: process.env.SYSTEMROOT, TEMP: process.env.TEMP,
          PYTHON_DOTENV_DISABLED: '1', PYTHONUTF8: '1', AUTH_JWT_SECRET: secret,
        },
      },
    );
    console.log(parity.stdout.trim());
  } catch (error) {
    if (error instanceof Error && 'stderr' in error) console.error(error.stderr);
    throw new Error('Local migration play test failed', { cause: error });
  }
} finally {
  await runtime?.dispose();
  await socket.stop();
  await db.close();
}
