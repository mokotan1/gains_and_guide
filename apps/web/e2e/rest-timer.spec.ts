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

test('새로고침과 화면 복귀 시 종료 시각에 맞춰 남은 시간을 복구한다', async ({ page }) => {
  const start = Date.parse('2026-12-30T12:00:00+09:00');
  const advanceTo = (ms: number) => page.clock.setFixedTime(new Date(start + ms));
  await advanceTo(0);
  await page.goto('/');
  const timer = page.getByRole('timer');
  await page.getByRole('button', { name: '휴식 시작' }).click();
  await advanceTo(12_500);
  await page.reload();
  await expect(timer).toHaveText('01:18');
  await expect(page.getByRole('button', { name: '휴식 일시정지' })).toBeVisible();

  await advanceTo(85_000);
  await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
  await expect(timer).toHaveText('00:05');
  await advanceTo(105_000);
  await page.evaluate(() => window.dispatchEvent(new Event('pageshow')));
  await expect(timer).toHaveText('00:00');
  await expect(page.getByText('휴식이 끝났습니다.')).toHaveCount(1);
  await page.getByRole('button', { name: '휴식 시작' }).click();
  await expect(timer).toHaveText('01:30');
});

test('일시정지한 시간은 새로고침 후에도 유지하고 재개할 때 소수 초도 보존한다', async ({ page }) => {
  const start = Date.parse('2026-12-30T12:00:00+09:00');
  const advanceTo = (ms: number) => page.clock.setFixedTime(new Date(start + ms));
  await advanceTo(0);
  await page.goto('/');
  const timer = page.getByRole('timer');
  const play = page.getByRole('button', { name: '휴식 시작' });
  await page.getByRole('button', { name: '1분', exact: true }).click();
  await play.click();
  await advanceTo(10_750);
  await page.getByRole('button', { name: '휴식 일시정지' }).click();
  await advanceTo(120_000);
  await page.reload();
  await expect(timer).toHaveText('00:50');
  await play.click();
  await advanceTo(120_250);
  await expect(timer).toHaveText('00:49');
  await page.getByRole('button', { name: '타이머 초기화' }).click();
  await advanceTo(130_000);
  await page.reload();
  await expect(timer).toHaveText('01:00');
  await expect(play).toBeVisible();
});
