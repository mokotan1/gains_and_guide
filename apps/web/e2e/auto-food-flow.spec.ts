import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('자동 전송을 켜고 새 식사를 저장하면 한 번만 전송하고 계정 사본은 중복 표시하지 않는다', async ({ page }) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'food@example.invalid';
  const writes: unknown[] = [];
  const records: { kind: string; id: string; date: string; data: unknown; version: number }[] = [];
  let readBack = false;
  await page.context().route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') return route.fulfill({ json: {
      access_token: 'mock-food', refresh_token: 'mock-refresh',
      expires_in: 3600, token_type: 'bearer',
      user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
    } });
    if (!url.pathname.startsWith('/rest/v1/rpc/')) return route.abort();
    expect(request.method()).toBe('POST');
    expect(request.headers().authorization).toBe('Bearer mock-food');
    const input = request.postDataJSON().p_input;
    if (url.pathname === '/rest/v1/rpc/save_record_v1') {
      writes.push(input);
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
      const matches = records.filter(row => row.date === input.date);
      if (matches.length) readBack = true;
      return route.fulfill({ json: { records: matches } });
    }
    return route.abort();
  });
  const button = (name: string) => page.getByRole('button', { name, exact: true });
  await page.goto(site + '/#profile');
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('mock-password');
  await button('로그인').click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  const toggle = page.getByRole('switch', { name: '새 기록 자동 전송', exact: true });
  await expect(toggle).not.toBeChecked();
  await toggle.click();
  await expect(toggle).toBeChecked();
  await button('식단').click();
  await button('식사 추가').click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('button', { name: '점심', exact: true }).click();
  await dialog.getByRole('button', { name: '직접 입력', exact: true }).click();
  await dialog.getByPlaceholder('음식이나 제품 이름').fill('가상 점심밥');
  await dialog.getByLabel('기준량당 열량', { exact: true }).fill('175');
  await dialog.getByLabel('먹은 양', { exact: true }).fill('2');
  expect(writes).toHaveLength(0);
  await dialog.getByRole('button', { name: '식사 저장', exact: true }).click();
  await expect(dialog).toHaveCount(0);
  await expect.poll(() => readBack).toBe(true);
  await expect(page.getByText('가상 점심밥', { exact: true })).toHaveCount(1);
  await button('프로필').click();
  await expect(page.locator('.sync-panel')).toContainText('동기화 완료');
  expect(writes).toEqual([{
    kind: 'food', expected_version: 0, id: expect.any(String), request_id: expect.any(String),
    date: expect.stringMatching(/^\d{4}-\d{2}-\d{2}$/),
    data: {
      meal: 'lunch', quantity: 2,
      food: expect.objectContaining({ id: expect.any(String), name: '가상 점심밥', unit: '회', basis: 1, kcal: 175 }),
    },
  }]);
});
