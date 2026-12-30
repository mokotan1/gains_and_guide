import { startWorker } from './runtime.js';
import { build } from 'esbuild';
import { fileURLToPath } from 'node:url';
import { randomBytes } from 'node:crypto';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { PGLiteSocketServer } from '@electric-sql/pglite-socket';
import { Miniflare } from 'miniflare';
import { createFixture } from './database.js';

const host = '127.0.0.1';
const secret = randomBytes(32).toString('hex');
const db = await createFixture();
const socket = new PGLiteSocketServer({ db, host, port: 0, maxConnections: 4 });
let runtime: Miniflare | undefined;
try {
  await db.exec(`insert into public.strength_seasons (slug, name, starts_at, ends_at, is_active)
    values ('pilot', '테스트 시즌', now() - interval '1 day', now() + interval '1 day', true)`);
  await socket.start();
  // Keep historical client parity checks isolated from the deployable bundle.
  const fixture = await build({
    entryPoints: [fileURLToPath(new URL('../src/competition-fixture.ts', import.meta.url))],
    bundle: true, write: false, platform: 'node', format: 'esm', conditions: ['workerd'],
    banner: { js: "import {createRequire} from 'node:module'; const require = createRequire('/worker.mjs');" },
  });
  runtime = await startWorker({
    HYPERDRIVE: 'postgres://postgres:pilot@' + socket.getServerConn() + '/postgres',
  }, { AUTH_JWT_SECRET: secret }, 0, fixture.outputFiles[0].text);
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
