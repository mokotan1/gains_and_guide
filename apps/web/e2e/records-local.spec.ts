import { randomUUID } from 'node:crypto';
import { expect, test } from '@playwright/test';

test('로컬 기록 서버로만 운동을 보내고 다른 계정과 분리한다', async ({ page }, info) => {
  test.skip(process.env.TEST_LOCAL_RECORDS !== '1', 'Requires infra/records/local.ps1 start');
  test.setTimeout(60000);
  const outside: string[] = [];
  await page.route('**/*', (route) => {
    const url = new URL(route.request().url());
    if (['http://127.0.0.1:3217', process.env.TEST_WORKER === '1' ? 'http://127.0.0.1:55331' : 'http://127.0.0.1:55321'].includes(url.origin))
      return route.continue();
    outside.push(url.origin);
    return route.abort();
  });
  const button = (name: string) => page.getByRole('button', { name, exact: true });
  const password = randomUUID();
  const owner = randomUUID() + '@example.com';
  async function login(email: string, signup: boolean) {
    if (signup) await button('이메일로 가입하기').click();
    await page.locator('input[name=email]').fill(email);
    await page.locator('input[name=password]').fill(password);
    await button(signup ? '테스트 계정 만들기' : '로그인').click();
    await expect(button('로그아웃')).toBeVisible();
    await page.getByRole('button', { name: /기록 비교/ }).click();
  }
  await page.goto('/');
  await page.getByLabel('백 스쿼트 1세트 중량').fill('42');
  await page.getByLabel('백 스쿼트 1세트 횟수').fill('8');
  await page.getByLabel('1세트 완료').click();
  await button('운동 저장').click();
  await expect(page.getByText('42kg × 8회')).toBeVisible();
  await button('프로필').click();
  await expect(page.getByText(/로컬 테스트용/)).toBeVisible();
  await page.locator('.account').screenshot({ path: info.outputPath('local-login.png') });
  const names = await page.evaluate(async () => (await indexedDB.databases()).map(d => d.name));
  expect(names).toContain('gains-guide-local-v1-test');
  expect(names).toContain('gains-guide-diary-v1-test');
  expect(names).not.toContain('gains-guide-local-v1');
  expect(names).not.toContain('gains-guide-diary-v1');
  await login(owner, true);
  await button('계정에 보내기').click();
  await page.getByRole('dialog').getByRole('button', { name: '1건 보내기' }).click();
  await expect(page.getByText('양쪽에 저장된 운동입니다.')).toBeVisible();
  await expect(button('계정에 보내기')).toHaveCount(0);
  await button('로그아웃').click();
  await login(randomUUID() + '@example.com', true);
  await expect(button('계정에 보내기')).toBeVisible();
  await expect(page.getByText('양쪽에 저장된 운동입니다.')).toHaveCount(0);
  await button('로그아웃').click();
  await login(owner, false);
  await expect(page.getByText('양쪽에 저장된 운동입니다.')).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  expect(outside).toEqual([]);
});

test('미전송 항목만 확인 후 한 번에 보내고 중단된 전송을 이어간다', async ({ page }, info) => {
  test.skip(process.env.TEST_WORKER !== '1', 'Requires isolated Worker and sample catalog');
  const button = (name: string) => page.getByRole('button', { name, exact: true });
  const dialog = page.getByRole('dialog');
  const writes: string[] = [];
  await page.route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (!['http://127.0.0.1:3217', 'http://127.0.0.1:55331'].includes(url.origin)) return route.abort();
    if (url.pathname.endsWith('/save_record_v1') && request.method() === 'POST') {
      const input = request.postDataJSON().p_input;
      expect(input.expected_version).toBe(0);
      writes.push(input.id);
      if (writes.length === 2) return route.fulfill({ status: 409, json: { code: 'PT409' } });
    }
    return route.continue();
  });
  await page.goto('/');
  await page.getByLabel('백 스쿼트 1세트 중량').fill('42');
  await page.getByLabel('백 스쿼트 1세트 횟수').fill('8');
  await page.getByLabel('1세트 완료').click();
  await button('운동 저장').click();
  await expect(page.getByText('42kg × 8회')).toBeVisible();
  await button('식단').click();
  await button('식사 추가').click();
  await button('바코드').click();
  await page.getByPlaceholder('8자리 또는 12~14자리').fill('8801007001647');
  await button('바코드로 찾기').click();
  await button('식사 저장').click();
  await expect(dialog).toHaveCount(0);
  await button('프로필').click();
  await button('이메일로 가입하기').click();
  await page.locator('input[name=email]').fill('pilot-' + randomUUID().slice(0, 8) + '@example.com');
  await page.locator('input[name=password]').fill(randomUUID());
  await button('테스트 계정 만들기').click();
  await expect(button('2건 계정에 보내기')).toBeVisible();
  await expect(page.locator('.sync-record')).toHaveCount(0);
  await page.screenshot({ path: info.outputPath('profile.png'), fullPage: true });
  await button('2건 계정에 보내기').click();
  await expect(dialog.getByRole('listitem')).toHaveCount(2);
  await dialog.getByRole('button', {name: '취소'}).click();
  expect(writes).toEqual([]);
  await button('2건 계정에 보내기').click();
  await button('2건 보내기').click();
  await expect(page.locator('.sync-panel').getByRole('alert')).toContainText('1건 저장 후');
  await button('1건 계정에 보내기').click();
  await button('1건 보내기').click();
  await expect(page.getByText('동기화 완료')).toHaveCount(2);
  expect(writes).toHaveLength(3);
  expect(writes[2]).toBe(writes[1]);
  expect(writes[0]).not.toBe(writes[1]);
  await button('기록 비교').click();
  await expect(page.locator('.sync-record')).toHaveCount(2);
  await page.locator('.sync-panel').screenshot({ path: info.outputPath('compared.png') });
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
});
