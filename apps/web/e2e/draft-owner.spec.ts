import { readFile } from 'node:fs/promises';
import { expect, test, type Page } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block', timezoneId: 'Asia/Seoul' });

test.beforeEach(async ({ context }) => {
  await context.route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') {
      const email = request.postDataJSON().email;
      const id = email === 'a@example.invalid' ? 'fixture-a' : 'fixture-b';
      return route.fulfill({ json: {
        access_token: 'access-' + id, refresh_token: 'refresh-' + id, token_type: 'bearer', expires_in: 3600,
        user: { id, email, app_metadata: { provider: 'email' } },
      } });
    }
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204 });
    if (url.pathname === '/rest/v1/rpc/export_account_records_v1') return route.fulfill({
      json: { account_id: request.postDataJSON().p_input.account_id, records: [], legacy: [] },
    });
    if (url.pathname === '/rest/v1/rpc/read_records_v1') return route.fulfill({ json: { records: [] } });
    return route.abort();
  });
});

const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });
const kg = (page: Page) => page.getByLabel('백 스쿼트 1세트 중량');
const done = (page: Page) => page.getByLabel('1세트 완료', { exact: true });
const idle = (page: Page) => expect(page.locator('.workspace')).toHaveAttribute('aria-busy', 'false');

async function login(page: Page, id: 'a' | 'b') {
  const email = id + '@example.invalid';
  await button(page, '프로필').click();
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('synthetic-password');
  await button(page, '로그인').click();
  await expect(page.locator('.account-user b')).toHaveText(email);
  await button(page, '운동 기록').click();
}

async function logout(page: Page) {
  await button(page, '프로필').click();
  await button(page, '로그아웃').click();
  await expect(page.locator('input[name=email]')).toBeVisible();
  await button(page, '운동 기록').click();
}

test('비로그인과 두 계정의 초안 분리, 자정 후 재시작과 재로그인 복원, 완료 시 해당 초안만 삭제', async ({ page }) => {
  // Keep time monotonic during reload. Playwright's clock may replay its
  // initial value before the authentication client restores the session.
  await page.addInitScript(() => {
    const instant = () => Date.parse(sessionStorage.getItem('test:after-midnight')
      ? '2026-12-31T00:00:05+09:00' : '2026-12-30T23:59:55+09:00');
    window.Date = new Proxy(Date, {
      construct: (DateClass, args) => Reflect.construct(DateClass, args.length ? args : [instant()]),
      get: (DateClass, key) => key === 'now' ? instant : Reflect.get(DateClass, key),
    });
  });
  await page.goto(site);
  await kg(page).fill('12');
  await idle(page);
  await login(page, 'a');
  await expect(kg(page)).toHaveValue('');
  await kg(page).fill('65');
  await page.getByLabel('백 스쿼트 1세트 횟수').fill('8');
  await done(page).click();
  await expect(done(page)).toHaveAttribute('aria-pressed', 'true');
  await page.evaluate(() => sessionStorage.setItem('test:after-midnight', 'yes'));
  await page.reload();
  await expect(kg(page)).toHaveValue('65');
  await expect(done(page)).toHaveAttribute('aria-pressed', 'true');
  await expect(page.locator('.hero')).toContainText('2026년 12월 30일');
  await logout(page);
  await expect(kg(page)).toHaveValue('12');
  await expect(done(page)).toHaveAttribute('aria-pressed', 'false');
  await login(page, 'b');
  await expect(kg(page)).toHaveValue('');
  await kg(page).fill('37');
  await idle(page);
  await button(page, '프로필').click();
  await button(page, '내 데이터 관리').click();
  const [file] = await Promise.all([page.waitForEvent('download'), button(page, '브라우저 JSON').click()]);
  const { browser } = JSON.parse(await readFile(await file.path(), 'utf8'));
  expect(browser.drafts).toHaveLength(1);
  expect(browser.drafts[0].draftType).toBe('current');
  expect(browser.drafts[0].movements[0].sets[0].kg).toBe('37');
  await page.getByRole('dialog').getByRole('button', { name: '닫기', exact: true }).click();
  await logout(page);
  await login(page, 'a');
  await expect(kg(page)).toHaveValue('65');
  await expect(page.getByText('520 kg')).toBeVisible();
  await expect(page.locator('.hero')).toContainText('2026년 12월 30일');
  await button(page, '운동 저장').click();
  await expect(page.locator('article').getByText('65kg × 8회')).toHaveCount(1);
  await logout(page);
  await expect(kg(page)).toHaveValue('12');
  await login(page, 'b');
  await expect(kg(page)).toHaveValue('37');
  await logout(page);
  await login(page, 'a');
  await expect(kg(page)).toHaveValue('');
});

test('같은 계정의 오래된 탭에서 완료해도 새 초안은 유지되고 로그아웃하면 충돌 메시지가 사라진다', async ({ page, context }) => {
  await page.goto(site);
  await login(page, 'a');
  await kg(page).fill('40');
  await page.getByLabel('백 스쿼트 1세트 횟수').fill('5');
  await done(page).click();
  await expect(done(page)).toHaveAttribute('aria-pressed', 'true');
  const other = await context.newPage();
  await other.goto(site);
  await login(other, 'a');
  await expect(kg(other)).toHaveValue('40');
  await kg(other).fill('55');
  await idle(other);
  await button(page, '운동 저장').click();
  await expect(page.getByText(/다른 탭의 기록과 충돌/)).toBeVisible();
  await logout(page);
  await expect(kg(page)).toHaveValue('');
  await expect(page.getByText(/다른 탭의 기록과 충돌/)).toHaveCount(0);
  await login(page, 'a');
  await expect(kg(page)).toHaveValue('55');
  await expect(done(page)).toHaveAttribute('aria-pressed', 'false');
});
