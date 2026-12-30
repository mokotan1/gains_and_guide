import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
const project = 'https://ckueipwreznrmwiuuegk.supabase.co';
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for a local personal build with mocked Supabase');
test.use({ serviceWorkers: 'block' });

test('회원 탈퇴는 정확한 확인 문구를 요구하고 성공 후 세션을 제거한다', async ({ page }) => {
  const user = {
    id: '12345678-2222-4222-8222-222222222222',
    email: 'close-account@example.invalid',
    app_metadata: { provider: 'email' },
    user_metadata: {},
  };
  const requests: unknown[] = [];
  await page.context().route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== project) return route.abort();
    switch (url.pathname) {
      case '/auth/v1/settings':
        return route.fulfill({ json: { external: { email: true } } });
      case '/auth/v1/token':
        if (url.searchParams.get('grant_type') !== 'password') return route.abort();
        return route.fulfill({ json: {
          access_token: 'synthetic-close-access',
          refresh_token: 'synthetic-close-refresh',
          token_type: 'bearer', expires_in: 3600, user,
        } });
      case '/auth/v1/logout':
        return route.fulfill({ status: 204 });
      case '/rest/v1/rpc/read_records_v1':
        return route.fulfill({ json: { records: [] } });
      case '/rest/v1/rpc/close_own_account_v1':
        expect(request.method()).toBe('POST');
        expect(request.headers().authorization).toBe('Bearer synthetic-close-access');
        requests.push(request.postDataJSON());
        return route.fulfill({ json: { closed: true } });
      default:
        return route.abort();
    }
  });

  await page.goto(site + '/#profile');
  const login = page.getByRole('button', { name: '로그인', exact: true });
  await page.locator('input[name=email]').fill(user.email);
  await page.locator('input[name=password]').fill('synthetic-password');
  await login.click();
  await expect(page.locator('.account-user b')).toHaveText(user.email);
  await page.getByRole('button', { name: '내 데이터 관리', exact: true }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('button', { name: '회원 탈퇴', exact: true }).click();
  const phrase = dialog.getByLabel('확인 문구');
  const confirm = dialog.getByRole('button', { name: '탈퇴 확정', exact: true });
  await expect(confirm).toBeDisabled();
  for (const invalid of ['기록 삭제', '회원탈퇴', '회원 탈퇴 ']) {
    await phrase.fill(invalid);
    await expect(confirm).toBeDisabled();
  }
  await phrase.fill('회원 탈퇴');
  await expect(confirm).toBeEnabled();
  expect(requests).toHaveLength(0);
  await confirm.click();
  await expect(page.locator('input[name=email]')).toBeVisible();
  await expect(page.locator('.account-user')).toHaveCount(0);
  await page.reload();
  await expect(login).toBeVisible();
  await expect(page.locator('.account-user')).toHaveCount(0);
  expect(requests).toEqual([
    { p_input: { account_id: user.id, action: 'close', confirm: '회원 탈퇴' } },
  ]);
});
