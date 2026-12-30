import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('자동 전송을 켜기 전에 저장한 운동은 남겨 두고 이후 운동만 한 번 전송한다', async ({ page }) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'workout@example.invalid';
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
      access_token: 'mock-workout', refresh_token: 'mock-refresh',
      expires_in: 3600, token_type: 'bearer',
      user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
    } });
    if (!url.pathname.startsWith('/rest/v1/rpc/')) return route.abort();
    expect(request.method()).toBe('POST');
    expect(request.headers().authorization).toBe('Bearer mock-workout');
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
  const save = async (kg: number) => {
    await button('운동 기록').click();
    await page.getByLabel('백 스쿼트 1세트 중량').fill(String(kg));
    await page.getByLabel('백 스쿼트 1세트 횟수').fill('5');
    await page.getByLabel('1세트 완료').click();
    await button('운동 저장').click();
    await expect(page.locator('article').getByText(kg + 'kg × 5회', { exact: true })).toBeVisible();
  };
  await page.goto(site + '/#profile');
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('mock-password');
  await button('로그인').click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  const toggle = page.getByRole('switch', { name: '새 기록 자동 전송', exact: true });
  await expect(toggle).not.toBeChecked();
  await save(35);
  await button('프로필').click();
  await expect(toggle).not.toBeChecked();
  expect(writes).toHaveLength(0);
  await toggle.click();
  await expect(toggle).toBeChecked();
  await save(62);
  await expect.poll(() => readBack).toBe(true);
  await button('프로필').click();
  await expect(toggle).toBeChecked();
  expect(writes).toEqual([{
    kind: 'workout', expected_version: 0, id: expect.any(String), request_id: expect.any(String),
    date: expect.stringMatching(/^\d{4}-\d{2}-\d{2}$/),
    data: {
      started_at: expect.any(String),
      sets: [{ id: expect.any(String), exercise_id: 'Barbell Squat', name: '백 스쿼트', kg: 62, reps: 5 }],
    },
  }]);
});
