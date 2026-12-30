import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block', timezoneId: 'Asia/Seoul' });

test('계정 유산소 기록은 중복 없이 읽기 전용으로 표시하고 로그아웃하면 기기 기록만 남긴다', async ({ page }) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'cardio@example.invalid';
  const date = '2026-12-30';
  await page.clock.setFixedTime(new Date(date + 'T12:00:00+09:00'));
  let localId = '';
  const unexpected: string[] = [];
  await page.context().route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') return route.fulfill({ json: {
      access_token: 'mock-cardio', refresh_token: 'mock-refresh', expires_in: 3600, token_type: 'bearer',
      user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
    } });
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204 });
    if (url.pathname === '/rest/v1/rpc/read_records_v1') return route.fulfill({ json: { records: [] } });
    if (url.pathname === '/rest/v1/rpc/export_account_records_v1') return route.fulfill({ json: {
      account_id: uid, records: [], legacy: [], metrics: [], timings: [], health: [
        { kind: 'cardio', id: localId, date, version: 2, data: { activity: '러닝', minutes: 30, distance: 5 } },
        { kind: 'cardio', id: 'bike', date: '2026-12-29', version: 1, data: { activity: '자전거', minutes: 20 } },
        { kind: 'cardio', id: 'invalid', date, version: 1, data: { activity: '수영', minutes: -1 } },
      ],
    } });
    unexpected.push(url.pathname);
    return route.abort();
  });

  const button = (name: string) => page.getByRole('button', { name, exact: true });
  const sessions = page.getByLabel('유산소 회차');
  const openReport = async () => {
    await button('리포트').click();
    await button('심폐 지구력').click();
  };
  await page.goto(site + '/#profile');
  await openReport();
  await button('유산소 기록 추가').click();
  await page.locator('input[name=activity]').fill('걷기');
  await page.locator('input[name=minutes]').fill('10');
  await button('유산소 기록 저장').click();
  await expect(sessions).toContainText('걷기');
  localId = await sessions.inputValue();

  await button('프로필').click();
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('mock-password');
  await button('로그인').click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  await openReport();
  await expect(sessions.locator('option')).toHaveText(['2026-12-30 · 러닝 · 2회차', '2026-12-29 · 자전거 · 1회차']);
  await expect(page.getByText('6:00 /km', { exact: true })).toBeVisible();
  await expect(page.getByText('50분', { exact: true })).toBeVisible();
  await expect(button('비교 조건 수정')).toHaveCount(0);
  await sessions.selectOption('bike');
  await expect(page.getByText('계정 기록 · 읽기 전용')).toBeVisible();
  await expect(button('비교 조건 수정')).toHaveCount(0);

  await button('프로필').click();
  await button('로그아웃').click();
  await expect(button('로그인')).toBeVisible();
  await openReport();
  await expect(sessions.locator('option')).toHaveText(['2026-12-30 · 걷기 · 1회차']);
  await button('비교 조건 수정').click();
  await expect(page.locator('input[name=minutes]')).toHaveValue('10');
  expect(unexpected).toEqual([]);
});
