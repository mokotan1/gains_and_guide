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
