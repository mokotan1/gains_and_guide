import { expect, test } from '@playwright/test';

test('Worker에서 찾은 식품과 바코드로 식사를 저장한다', async ({ page }, info) => {
  test.skip(process.env.TEST_WORKER !== '1', 'Requires disposable Worker fixtures');
  const api = 'http://127.0.0.1:55331';
  const paths: string[] = [];
  const outside: string[] = [];
  await page.route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin === api) paths.push(url.pathname);
    else if (url.origin !== 'http://127.0.0.1:3217') {
      outside.push(url.origin);
      return route.abort();
    }
    return route.continue();
  });
  const button = (name: string) => page.getByRole('button', { name, exact: true });
  const dialog = page.getByRole('dialog');
  await page.goto('/#nutrition');
  await button('식사 추가').click();
  await page.getByPlaceholder('식품 이름 검색').fill('시험식품');
  await expect(dialog).toContainText('시험식품');
  expect(paths).toContain('/v1/foods/catalog');
  await button('바코드').click();
  await page.getByPlaceholder('8자리 또는 12~14자리').fill('8801007001647');
  await button('바코드로 찾기').click();
  await expect(page.getByLabel('먹은 양', { exact: true })).toBeVisible();
  expect(paths).toContain('/v1/products');
  await button('식사 저장').click();
  await expect(dialog).toHaveCount(0);
  await page.reload();
  await expect(page.getByText('시험식품', { exact: true })).toBeVisible();
  expect(outside).toEqual([]);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.screenshot({ path: info.outputPath('worker-food.png') });
});
