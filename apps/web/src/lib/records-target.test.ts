import { buildApiOrigin, buildTarget } from '../../scripts/build-target';
import { afterEach, expect, it, vi } from 'vitest';

afterEach(() => {
  vi.unstubAllEnvs();
  vi.resetModules();
});

it.each([undefined, 'local', 'persnoal', 'preview', 'personal'])('기록 저장 환경 %s', async target => {
  vi.stubEnv('NEXT_PUBLIC_RECORDS_TARGET', target);
  const config = await import('./records-target');
  const personal = target === 'personal';
  expect(config.previewMode).toBe(target === 'preview');
  expect(config.project).toBe(personal
    ? 'https://ckueipwreznrmwiuuegk.supabase.co' : 'http://127.0.0.1:55321');
  expect(config.localRecordsMode).toBe(!personal);
  expect(config.publishableKey.startsWith('sb_publishable_')).toBe(personal);
  expect(config.recordsDatabaseName('diary')).toBe(personal ? 'diary' : 'diary-test');
});

it('호스팅 업체와 관계없이 미리보기는 개인 서버에 연결하지 않는다', () => {
  for (const env of [{ GG_PREVIEW: '1' }, { VERCEL_ENV: 'preview' }]) {
    expect(buildTarget({ ...env, npm_lifecycle_event: 'build' })).toBe('preview');
    for (const command of ['dev:personal', 'build:personal']) {
      expect(() => buildTarget({ ...env, npm_lifecycle_event: command })).toThrow();
    }
  }
  expect(() => buildTarget({ GG_PREVIEW: 'typo' })).toThrow();
});

it('Worker 경로는 개인 빌드 설정과 무관하게 브라우저 저장소 구분을 유지한다', async () => {
  vi.stubEnv('NEXT_PUBLIC_RECORDS_TARGET', 'worker');
  vi.stubEnv('NEXT_PUBLIC_GG_API_ORIGIN', 'https://api.example.test');
  const config = await import('./records-target');
  expect(config.project).toBe('https://api.example.test');
  expect(config.publishableKey).toBe('worker-client');
  expect(config.recordsDatabaseName('diary')).toBe('diary');
});

it('Worker 오리진은 로컬에서 루프백만 허용하고 미리보기에서는 무시한다', () => {
  const remote = { GG_API_ORIGIN: 'https://api.example.test' };
  expect(buildApiOrigin({ ...remote, GG_PREVIEW: '1' })).toBe('');
  expect(buildApiOrigin({ ...remote, npm_lifecycle_event: 'build:personal' })).toBe(remote.GG_API_ORIGIN);
  expect(() => buildApiOrigin(remote)).toThrow();
  expect(buildApiOrigin({ GG_API_ORIGIN: 'http://127.0.0.1:55331/' })).toBe('http://127.0.0.1:55331');
  for (const address of ['http://api.example.test', 'https://name@api.example.test',
    'https://api.example.test/path', 'https://api.example.test/#', 'https://api.example.test\\path']) {
    expect(() => buildApiOrigin({ GG_API_ORIGIN: address, npm_lifecycle_event: 'build:personal' })).toThrow();
  }
});
