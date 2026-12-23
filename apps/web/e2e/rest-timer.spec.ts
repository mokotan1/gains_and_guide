import { expect, test } from '@playwright/test';

test('분·초 입력 검증, 설정 유지와 프리셋 복귀', async ({ page }, info) => {
  await page.goto('/');
  const timer = page.getByRole('timer');
  const edit = page.getByRole('button', { name: '직접 입력' });
  await expect(timer).toHaveText('01:30');
  await edit.click();
  const apply = page.getByRole('button', { name: '적용' });
  await apply.click();
  await expect(page.getByText('1초 이상 입력하세요.')).toBeVisible();
  const minutes = page.getByLabel('분', { exact: true });
  const seconds = page.getByLabel('초', { exact: true });
  await seconds.fill('60');
  await apply.click();
  await expect(page.getByText(/0~59/)).toBeVisible();
  await minutes.fill('2');
  await seconds.fill('15');
  await page.locator('section.timer').screenshot({ path: info.outputPath('edit.png') });
  await seconds.press('Enter');
  await expect(timer).toHaveText('02:15');
  await page.reload();
  await expect(timer).toHaveText('02:15');
  await page.locator('section.timer').screenshot({ path: info.outputPath('custom.png') });
  await page.getByRole('button', { name: '2분', exact: true }).click();
  await expect(timer).toHaveText('02:00');
});

test('실행 중 편집을 취소하면 남은 시간을 이어가고 적용하면 새 시간으로 시작한다', async ({ page }) => {
  await page.goto('/');
  const timer = page.getByRole('timer');
  const edit = page.getByRole('button', { name: '직접 입력' });
  await page.getByRole('button', { name: '휴식 시작' }).click();
  await expect(timer).not.toHaveText('01:30');
  await edit.click();
  await page.getByLabel('초', { exact: true }).fill('45');
  await page.getByRole('button', { name: '취소' }).click();
  await expect(timer).toHaveText(/^01:2[0-9]$/);
  await edit.click();
  await page.getByLabel('초', { exact: true }).fill('2');
  await page.getByRole('button', { name: '적용' }).click();
  await expect(timer).toHaveText('00:02');
  await expect(timer).toHaveText('00:00');
  await page.getByRole('button', { name: '타이머 초기화' }).click();
  await expect(timer).toHaveText('00:02');
});
