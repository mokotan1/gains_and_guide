import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('비로그인 기기 기록 삭제는 확인 문구가 일치하면 브라우저 기록만 비우고 다시 로드한다', async ({ page }) => {
  const requests: string[] = [];
  await page.context().route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin === site) return route.continue();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname.startsWith('/rest/')) requests.push(url.pathname);
    return route.abort();
  });
  await page.goto(site + '/#profile');
  const manage = page.getByRole('button', { name: '내 데이터 관리', exact: true });
  await expect(manage).toBeVisible();
  const counts = (seed = false) => page.evaluate(async write => {
    const row = { id: 'mock-lift', date: '2026-01-01', movements: [] };
    const read = (name: string, stores: string[]) => new Promise<number[]>((resolve, reject) => {
      const opening = indexedDB.open(name);
      opening.onupgradeneeded = () => opening.transaction!.abort();
      opening.onerror = () => reject(opening.error);
      opening.onsuccess = () => {
        const db = opening.result;
        const tx = db.transaction(stores, write ? 'readwrite' : 'readonly');
        tx.onabort = () => reject(tx.error);
        if (write) {
          if (stores.includes('history')) {
            tx.objectStore('history').put(row);
            tx.objectStore('drafts').put({ ...row, id: 'mock-plan' }, 'plan-mock');
          } else {
            tx.objectStore('days').put({ date: row.date, activity: {}, version: 1 });
          }
        }
        const checks = stores.map(store => tx.objectStore(store).count());
        tx.oncomplete = () => resolve(checks.map(req => req.result));
        db.close();
      };
    });
    if (write) localStorage.setItem('mock-unrelated', 'keep');
    return [
      ...await read('gains-guide-local-v1', ['history', 'drafts']),
      ...await read('gains-guide-diary-v1', ['days']),
    ];
  }, seed);
  expect(await counts(true)).toEqual([1, 1, 1]);
  await manage.click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('button', { name: '브라우저 기록 삭제', exact: true }).click();
  const confirm = dialog.getByRole('button', { name: '삭제 확정', exact: true });
  const phrase = dialog.getByLabel('확인 문구');
  await expect(confirm).toBeDisabled();
  for (const invalid of ['기록 삭제', '기기 삭제 ']) {
    await phrase.fill(invalid);
    await expect(confirm).toBeDisabled();
  }
  expect(await counts()).toEqual([1, 1, 1]);
  await phrase.fill('기기 삭제');
  await expect(confirm).toBeEnabled();
  await Promise.all([
    page.waitForEvent('framenavigated', frame => frame === page.mainFrame()),
    confirm.click(),
  ]);
  await expect(manage).toBeVisible();
  expect(await page.evaluate(() => (performance.getEntriesByType('navigation')[0] as PerformanceNavigationTiming).type)).toBe('reload');
  expect(await counts()).toEqual([0, 0, 0]);
  expect(await page.evaluate(() => localStorage.getItem('mock-unrelated'))).toBe('keep');
  expect(requests).toEqual([]);
});
