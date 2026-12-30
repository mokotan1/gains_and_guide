import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block', timezoneId: 'Asia/Seoul' });

test('로그인 즉시 프로필과 소모 열량에 계정 신체·활동 기록이 반영되고 로그아웃하면 사라진다', async ({ page }) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'health@example.invalid';
  const today = '2026-12-30';
  await page.clock.setFixedTime(new Date(today + 'T12:00:00+09:00'));
  const records = [{
    kind: 'goal', id: 'goal', date: '1970-01-01', version: 1,
    data: { mode: 'fixedPlusExercise', fixed: 2150, factor: 1.4, deficit: 300 },
  }];
  const health = [
    { kind: 'body', id: today, date: today, version: 1,
      data: { kind: 'heightWeight', weight: 70, height: 180, muscle: 32, age: 30, sex: 'male' } },
    { kind: 'activity', id: today, date: today, version: 1,
      data: { steps: 5321, life: 300, exercise: 100 } },
  ];
  const unexpected: string[] = [];
  let reads = 0;
  await page.context().route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') return route.fulfill({ json: {
      access_token: 'mock-health', refresh_token: 'mock-health-refresh', expires_in: 3600, token_type: 'bearer',
      user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
    } });
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204 });
    if (url.pathname === '/rest/v1/rpc/read_records_v1') return route.fulfill({ json: { records } });
    if (url.pathname === '/rest/v1/rpc/export_account_records_v1') {
      expect(request.method()).toBe('POST');
      expect(request.headers().authorization).toBe('Bearer mock-health');
      expect(request.postDataJSON()).toEqual({ p_input: { account_id: uid } });
      reads++;
      return route.fulfill({ json: { account_id: uid, records, legacy: [], metrics: [], timings: [], health } });
    }
    unexpected.push(url.pathname);
    return route.abort();
  });

  const button = (name: string) => page.getByRole('button', { name, exact: true });
  const body = page.locator('.body-values strong');
  const targets = page.locator('.profile-targets strong');
  const panel = (name: string) => page.locator('section.panel').filter({
    has: page.getByRole('heading', { name, exact: true }),
  });
  const projected = panel('하루 예상 소모 열량');
  const breakdown = panel('소모 열량 구성').locator('dd');
  const steps = panel('하루 걸음').locator('strong');
  const openReport = async () => {
    await button('리포트').click();
    await button('소모 열량').click();
    await expect(page.getByLabel('소모 열량 날짜')).toHaveValue(today);
  };

  await page.goto(site + '/#profile');
  await expect(body).toHaveText(['—', '—', '—']);
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('mock-password');
  await button('로그인').click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  await expect.poll(() => reads).toBeGreaterThan(0);
  await expect(body).toHaveText(['70 kg', '32 kg', '180 cm']);
  await expect(targets).toHaveText(['1,680 kcal', '2,250 kcal']);
  await openReport();
  await expect(projected.locator('strong')).toHaveText('2,080 kcal');
  await expect(projected.locator('dd')).toHaveText(['1,240 kcal', '—', '2,250 kcal']);
  await expect(breakdown).toHaveText(['1,680 kcal', '300 kcal', '100 kcal']);
  await expect(steps).toHaveText('5,321보');

  await button('프로필').click();
  await button('로그아웃').click();
  await expect(button('로그인')).toBeVisible();
  await expect(body).toHaveText(['—', '—', '—']);
  await expect(targets).toHaveText(['—', '—']);
  await openReport();
  await expect(projected.locator('strong')).toHaveText('—');
  await expect(projected.locator('dd')).toHaveText(['—', '—', '—']);
  await expect(breakdown).toHaveText(['—', '—', '—']);
  await expect(steps).toHaveText('미기록');
  expect(unexpected).toEqual([]);
});
