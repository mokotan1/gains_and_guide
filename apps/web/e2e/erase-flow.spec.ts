import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('계정 기록 전체 삭제는 정확한 확인 문구와 최근 로그인이 필요하다', async ({ page }) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'erase@example.invalid';
  let logins = 0;
  const attempts: number[] = [];
  const unexpected: string[] = [];
  await page.context().route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') {
      expect(url.searchParams.get('grant_type')).toBe('password');
      logins++;
      return route.fulfill({ json: {
        access_token: 'mock-erase-' + logins, refresh_token: 'mock-refresh-' + logins,
        expires_in: 3600, token_type: 'bearer',
        user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
      } });
    }
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204 });
    if (url.pathname === '/rest/v1/rpc/export_account_records_v1')
      return route.fulfill({ json: { account_id: uid, records: [], legacy: [], metrics: [], timings: [] } });
    if (url.pathname === '/rest/v1/rpc/read_records_v1') return route.fulfill({ json: { records: [] } });
    if (url.pathname === '/rest/v1/rpc/erase_account_records_v1') {
      expect(request.method()).toBe('POST');
      expect(request.headers().authorization).toBe('Bearer mock-erase-' + logins);
      expect(request.postDataJSON()).toEqual({
        p_input: { account_id: uid, action: 'erase', confirm: '기록 삭제', target: 'all' },
      });
      attempts.push(logins);
      if (logins === 1) return route.fulfill({
        status: 422, json: { code: 'PT422', message: 'recent_login_required' },
      });
      return route.fulfill({ json: { deleted: 3 } });
    }
    unexpected.push(url.pathname);
    return route.abort();
  });

  await page.goto(site + '/#profile');
  const dialog = page.getByRole('dialog');
  const input = dialog.getByLabel('확인 문구');
  const submit = dialog.getByRole('button', { name: '삭제 확정', exact: true });
  for (const session of [1, 2]) {
    await page.locator('input[name=email]').fill(email);
    await page.locator('input[name=password]').fill('mock-password');
    await page.getByRole('button', { name: '로그인', exact: true }).click();
    await expect(page.locator('.account-user b')).toHaveText(email);
    await page.getByRole('button', { name: '내 데이터 관리', exact: true }).click();
    await dialog.getByRole('button', { name: '계정 기록 전체 삭제', exact: true }).click();
    await expect(input).toHaveValue('');
    await expect(submit).toBeDisabled();
    for (const wrong of ['회원 탈퇴', '기록 삭제 ', '기록삭제']) {
      await input.fill(wrong);
      await expect(submit).toBeDisabled();
    }
    expect(attempts).toHaveLength(session - 1);
    await input.fill('기록 삭제');
    await expect(submit).toBeEnabled();
    await submit.click();
    if (session === 1) {
      await expect(dialog).toContainText('다시 로그인');
      await expect(dialog).not.toContainText('건을 삭제했어요');
      await page.keyboard.press('Escape');
      await page.getByRole('button', { name: '로그아웃' }).click();
    } else {
      await expect(dialog).toContainText('3건을 삭제했어요');
    }
  }
  expect(attempts).toEqual([1, 2]);
  expect(unexpected).toEqual([]);
});
