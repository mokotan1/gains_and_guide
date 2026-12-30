import { test, expect } from '@playwright/test';

test('운동 입력, 복구, 저장 및 검색', async ({ page }, info) => {
  const errors: Error[] = [];
  page.on('pageerror', e => errors.push(e));
  await page.goto('/');
  const kg = page.getByLabel('백 스쿼트 1세트 중량');
  const reps = page.getByLabel('백 스쿼트 1세트 횟수');
  const done = page.getByLabel('1세트 완료');
  await expect(kg).toBeVisible();
  await page.evaluate(async () => {
    await document.fonts.ready;
    await Promise.all(Array.from(document.images, image => image.decode()));
  });
  await page.screenshot({path: info.outputPath('workout.png'), fullPage:true});
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await done.click();
  await expect(page.getByRole('alert').filter({hasText:'중량과 횟수'})).toBeVisible();
  await kg.fill('62.5');
  await reps.fill('8');
  await done.click();
  await expect(page.getByText('500 kg')).toBeVisible();
  await page.reload();
  await expect(kg).toHaveValue('62.5');
  await expect(done).toHaveAttribute('aria-pressed','true');
  await page.getByRole('button',{name:'운동 저장'}).click();
  await expect(page.getByText('62.5kg × 8회')).toBeVisible();
  await page.reload();
  await page.getByRole('button',{name:'리포트',exact:true}).click();
  await expect(page.getByText('62.5kg × 8회')).toBeVisible();
  await page.getByRole('button',{name:'운동 기록하기'}).click();
  await page.getByRole('button',{name:'운동 추가'}).click();
  await page.getByLabel('운동 검색').fill('풀업');
  await page.getByRole('button',{name:'풀업 Pullups',exact:true}).click();
  await expect(page.getByLabel('풀업 1세트 중량')).toBeVisible();
  await page.getByRole('button',{name:'휴식 시작'}).click();
  await expect(page.getByRole('timer')).not.toHaveText('01:30');
  expect(errors).toEqual([]);
});

test('이전 탭은 최신 초안을 덮어쓰지 않는다', async ({ page, context }) => {
  const field = '백 스쿼트 1세트 중량';
  await page.goto('/');
  const input = page.getByLabel(field);
  await input.evaluate(element => {
    window.addEventListener('input', () => {
      const leaving = new Event('beforeunload', { cancelable: true });
      element.setAttribute('data-guarded', String(!window.dispatchEvent(leaving)));
    }, { once: true });
  });
  await input.fill('40');
  await expect(input).toHaveAttribute('data-guarded', 'true');
  await expect(page.locator('.workspace')).toHaveAttribute('aria-busy', 'false');
  expect(await page.evaluate(() => window.dispatchEvent(new Event('beforeunload', { cancelable: true })))).toBe(true);
  const other = await context.newPage();
  await other.goto('/');
  await expect(other.getByLabel(field)).toHaveValue('40');
  await other.getByLabel(field).fill('50');
  await expect(other.locator('.workspace')).toHaveAttribute('aria-busy', 'false');
  await other.reload();
  await expect(other.getByLabel(field)).toHaveValue('50');
  await page.getByLabel(field).fill('60');
  await expect(page.getByText(/다른 탭의 기록과 충돌/)).toBeVisible();
  await expect(page.locator('.workspace')).toHaveAttribute('aria-busy', 'false');
  await page.reload();
  await expect(page.getByLabel(field)).toHaveValue('50');
});
