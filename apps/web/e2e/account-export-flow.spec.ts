import { readFile } from 'node:fs/promises';
import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
const project = 'https://ckueipwreznrmwiuuegk.supabase.co';
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('계정 JSON과 CSV에는 전체 기간의 내 기록만 담기고 인증 정보는 빠진다', async ({ page }) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'export@example.invalid';
  const archive = {
    records: [{
      kind: 'workout', id: 'lift-1', version: 2, date: '2026-01-13',
      data: {
        started_at: '2026-01-13T10:00:00Z',
        sets: [{ id: 'set-1', exercise_id: 'press', name: '가상 프레스', kg: 25, reps: 6 }],
      },
    }],
    legacy: [{ id: 12, client_row_key: 'old-1', date: '2024-09-19', name: '이전 운동', sets: 1, reps: 4, weight: 16 }],
    metrics: [{ local_date: '2026-01-13', tz: 'Asia/Seoul', metrics: { steps: 1234 }, version: 1 }],
    timings: [{ local_date: '2026-01-13', session_id: 'lift-1', set_id: 'set-1', started_ms: 0, ended_ms: 12000, rest_seconds: 37 }],
  };
  const exportsRequested: unknown[] = [];
  await page.context().route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== project) return route.abort();
    switch (url.pathname) {
      case '/auth/v1/settings':
        return route.fulfill({ json: { external: { email: true } } });
      case '/auth/v1/token':
        return route.fulfill({ json: {
          access_token: 'synthetic-access', refresh_token: 'synthetic-refresh',
          provider_token: 'synthetic-provider', expires_in: 3600, token_type: 'bearer',
          user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
        } });
      case '/rest/v1/rpc/read_records_v1':
        return route.fulfill({ json: { records: [] } });
      case '/rest/v1/rpc/export_account_records_v1':
        if (request.method() !== 'POST' || request.headers().authorization !== 'Bearer synthetic-access')
          return route.abort();
        exportsRequested.push(request.postDataJSON());
        return route.fulfill({ json: { account_id: uid, ...archive } });
      default:
        return route.abort();
    }
  });
  await page.goto(site + '/#profile');
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('synthetic-password');
  await page.getByRole('button', { name: '로그인', exact: true }).click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  await page.getByRole('button', { name: '내 데이터 관리', exact: true }).click();
  const dialog = page.getByRole('dialog');
  for (const format of ['JSON', 'CSV']) {
    const [file] = await Promise.all([
      page.waitForEvent('download'),
      dialog.getByRole('button', { name: '계정 ' + format, exact: true }).click(),
    ]);
    expect(file.suggestedFilename().toLowerCase()).toMatch(new RegExp('[.]' + format.toLowerCase() + '$'));
    const text = await readFile(await file.path(), 'utf8');
    expect(text).not.toMatch(/synthetic-|access_token|refresh_token|provider_token|export@example\.invalid/);
    if (format === 'JSON') {
      const data = JSON.parse(text.replace(/^\uFEFF/, ''));
      expect(data.account_id).toBe(uid);
      expect(data.account).toEqual(archive);
      expect(data).not.toHaveProperty('browser');
    } else {
      const lines = text.trim().split(/\r?\n/);
      expect(lines).toHaveLength(5);
      expect(lines.slice(1).every(line => line.startsWith('"계정",'))).toBe(true);
      expect(text).toContain('가상 프레스 25kg × 6회');
      expect(text).toContain('2024-09-19');
      expect(text).toContain('"1234"');
      expect(text).toContain('"37"');
    }
  }
  expect(exportsRequested.length).toBeGreaterThan(0);
  for (const body of exportsRequested) expect(body).toEqual({ p_input: { account_id: uid } });
});
