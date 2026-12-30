import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('개별 기록 삭제 중 버전 충돌이 생기면 최신 목표를 다시 선택하고 확인해야 한다', async ({ page }) => {
  const uid = '12345678-2222-4222-8222-222222222222';
  const email = 'single-erase@example.invalid';
  const attempts: unknown[] = [];
  const snapshots: number[] = [];
  await page.context().route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') return route.fulfill({ json: {
      access_token: 'mock-single', refresh_token: 'mock-refresh', expires_in: 3600, token_type: 'bearer',
      user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
    } });
    if (url.pathname === '/rest/v1/rpc/read_records_v1') return route.fulfill({ json: { records: [] } });
    if (request.method() !== 'POST' || request.headers().authorization !== 'Bearer mock-single')
      return route.abort();
    if (url.pathname === '/rest/v1/rpc/export_account_records_v1') {
      expect(request.postDataJSON()).toEqual({ p_input: { account_id: uid } });
      const version = attempts.length === 0 ? 7 : 8;
      snapshots.push(version);
      return route.fulfill({ json: {
        account_id: uid, legacy: [], metrics: [], timings: [],
        records: [{
          kind: 'goal', id: 'goal', date: '1970-01-01', version,
          data: { mode: 'fixed', factor: 1.3, deficit: 0, fixed: version === 7 ? 1900 : 2100 },
        }],
      } });
    }
    if (url.pathname === '/rest/v1/rpc/erase_account_records_v1') {
      attempts.push(request.postDataJSON());
      if (attempts.length === 1) return route.fulfill({
        status: 409, json: { code: 'PT409', message: 'version_conflict' },
      });
      return route.fulfill({ json: { deleted: 1 } });
    }
    return route.abort();
  });

  await page.goto(site + '/#profile');
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('mock-password');
  await page.getByRole('button', { name: '로그인', exact: true }).click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  await page.getByRole('button', { name: '내 데이터 관리', exact: true }).click();
  const dialog = page.getByRole('dialog');
  const picker = dialog.getByRole('combobox');
  const phrase = dialog.getByLabel('확인 문구');
  const confirm = dialog.getByRole('button', { name: '삭제 확정' });
  for (const kcal of [1900, 2100]) {
    await dialog.getByRole('button', { name: '기록 선택 삭제', exact: true }).click();
    await expect(picker).toHaveValue('');
    await expect(phrase).toHaveValue('');
    await phrase.fill('기록 삭제');
    await expect(confirm).toBeDisabled();
    await picker.selectOption({ label: '고정 목표 · ' + kcal + ' kcal' });
    await expect(phrase).toHaveValue('');
    await expect(confirm).toBeDisabled();
    await phrase.fill('기록 삭제');
    await confirm.click();
    if (kcal === 1900) {
      await expect(dialog).toContainText('기록이 변경됐어요. 다시 선택하세요.');
      await expect(picker).toHaveCount(0);
      expect(attempts).toHaveLength(1);
    } else {
      await expect(dialog).toContainText('계정 기록 1건을 삭제했어요.');
    }
  }
  expect([...new Set(snapshots)]).toEqual([7, 8]);
  expect(attempts).toEqual([7, 8].map(version => ({
    p_input: { account_id: uid, action: 'erase', confirm: '기록 삭제', target: { kind: 'goal', id: 'goal', version } },
  })));
});
