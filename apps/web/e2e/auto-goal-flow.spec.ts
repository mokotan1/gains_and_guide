import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('체성분과 고정 섭취 목표를 함께 저장하면 목표 설정만 자동 전송한다', async ({ page }) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'goal@example.invalid';
  const writes: unknown[] = [];
  const unexpected: string[] = [];
  const records: unknown[] = [];
  let readBack = false;
  await page.context().route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') return route.fulfill({ json: {
      access_token: 'mock-goal', refresh_token: 'mock-refresh',
      expires_in: 3600, token_type: 'bearer',
      user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
    } });
    if (!url.pathname.startsWith('/rest/')) return route.abort();
    expect(request.method()).toBe('POST');
    expect(request.headers().authorization).toBe('Bearer mock-goal');
    const input = request.postDataJSON().p_input;
    if (url.pathname === '/rest/v1/rpc/save_record_v1') {
      writes.push(request.postDataJSON());
      const { kind, id, date, data } = input;
      records.push({ kind, id, date, data, version: 1 });
      return route.fulfill({ json: { version: 1 } });
    }
    if (url.pathname === '/rest/v1/rpc/export_account_records_v1') {
      expect(input).toEqual({ account_id: uid });
      if (records.length) readBack = true;
      return route.fulfill({ json: { account_id: uid, records, legacy: [], metrics: [], timings: [] } });
    }
    if (url.pathname === '/rest/v1/rpc/read_records_v1') {
      if (records.length) readBack = true;
      return route.fulfill({ json: { records } });
    }
    unexpected.push(url.pathname);
    return route.abort();
  });

  await page.goto(site + '/#profile');
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('mock-password');
  await page.getByRole('button', { name: '로그인', exact: true }).click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  const toggle = page.getByRole('switch', { name: '새 기록 자동 전송', exact: true });
  await expect(toggle).not.toBeChecked();
  await toggle.click();
  await expect(toggle).toBeChecked();
  await page.getByRole('button', { name: '기초대사량 계산기', exact: true }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('combobox', { name: '계산 방식' }).selectOption('weightOnly');
  await dialog.getByLabel('체중', { exact: true }).fill('65.5');
  await dialog.getByLabel('골격근량', { exact: true }).fill('27.5');
  await dialog.getByRole('combobox', { name: '목표 방식' }).selectOption('fixed');
  await dialog.getByLabel('고정 목표', { exact: true }).fill('2150');
  await dialog.getByRole('combobox', { name: '생활 활동 계수' }).selectOption('1.4');
  expect(writes).toHaveLength(0);
  await dialog.getByRole('button', { name: '체성분·목표 저장' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(page.locator('.body-values')).toContainText('65.5');
  await expect(page.locator('.body-values')).toContainText('27.5');
  await expect.poll(() => readBack).toBe(true);
  expect(unexpected).toEqual([]);
  expect(writes).toEqual([{ p_input: {
    kind: 'goal', id: 'goal', date: '1970-01-01', expected_version: 0, request_id: expect.any(String),
    data: { mode: 'fixed', factor: 1.4, fixed: 2150, deficit: 300 },
  } }]);
});
