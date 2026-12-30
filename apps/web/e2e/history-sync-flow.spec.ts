import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('로그인 즉시 과거 운동과 이전 앱 운동이 연결되고 로그아웃하면 모두 사라진다', async ({ page }) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'history@example.invalid';
  const legacyRowId = crypto.randomUUID().replaceAll('-', '');
  const unexpected: string[] = [];
  let reads = 0;
  await page.context().route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') return route.fulfill({ json: {
      access_token: 'mock-history', refresh_token: 'mock-history-refresh', expires_in: 3600, token_type: 'bearer',
      user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
    } });
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204 });
    if (url.pathname === '/rest/v1/rpc/read_records_v1') return route.fulfill({ json: { records: [] } });
    if (url.pathname === '/rest/v1/rpc/export_account_records_v1') {
      expect(request.method()).toBe('POST');
      expect(request.headers().authorization).toBe('Bearer mock-history');
      expect(request.postDataJSON()).toEqual({ p_input: { account_id: uid } });
      reads++;
      return route.fulfill({ json: {
        account_id: uid,
        records: [{
          kind: 'workout', id: 'old-session', date: '2024-09-18', version: 1,
          data: { started_at: '2024-09-18T04:00:00Z', sets: [
            { id: 'first', exercise_id: 'squat', name: '연동 스쿼트', kg: 73, reps: 6 },
          ] },
        }],
        legacy: [{
          id: 123, client_row_key: legacyRowId, date: '2024-02-20',
          name: '이전 프레스', sets: 1, weight: 32, reps: 9, is_bodyweight: false, is_failed: false,
          is_deload: false, rpe: 7, synced_at: '2024-02-20T04:00:00Z',
        }],
        metrics: [], timings: [],
      } });
    }
    unexpected.push(url.pathname);
    return route.abort();
  });
  const button = (name: string) => page.getByRole('button', { name, exact: true });
  await page.goto(site + '/#profile');
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('mock-password');
  await button('로그인').click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  await expect.poll(() => reads).toBeGreaterThan(0);
  await page.getByRole('button', { name: /^(리포트|운동 내역)$/ }).click();
  const articles = page.locator('article.panel');
  await expect(articles.filter({ hasText: '연동 스쿼트' })).toContainText('73kg × 6회');
  await expect(articles.filter({ hasText: '이전 프레스' })).toContainText('32kg × 9회');
  await button('프로필').click();
  await button('로그아웃').click();
  await expect(button('로그인')).toBeVisible();
  await page.getByRole('button', { name: /^(리포트|운동 내역)$/ }).click();
  await expect(page.getByText('아직 저장한 운동이 없습니다.')).toBeVisible();
  await expect(page.locator('main')).not.toContainText(/연동 스쿼트|이전 프레스/);
  expect(unexpected).toEqual([]);
});
