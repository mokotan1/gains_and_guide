import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block', timezoneId: 'Asia/Seoul' });

test('건강 기록은 매번 동의한 뒤 허용된 값만 전송하고 기존 기록은 유지한다', async ({ page }, info) => {
  const uid = '12345678-1111-4111-8111-111111111111';
  const email = 'upload@example.invalid';
  const date = '2026-12-30';
  const sent: unknown[] = [];
  const unexpected: string[] = [];
  const health: unknown[] = [
    { kind: 'activity', id: date, date, data: { steps: 4500 }, version: 2 },
  ];
  let resume!: () => void;
  const waitForProgress = new Promise<void>(resolve => { resume = resolve; });
  await page.clock.setFixedTime(new Date(date + 'T12:00:00+09:00'));
  await page.context().route('**/*', async route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin === site) return route.continue();
    if (url.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
    if (url.pathname === '/auth/v1/settings') return route.fulfill({ json: { external: { email: true } } });
    if (url.pathname === '/auth/v1/token') return route.fulfill({ json: {
      access_token: 'mock-upload', refresh_token: 'mock-refresh', expires_in: 3600, token_type: 'bearer',
      user: { id: uid, email, app_metadata: { provider: 'email' }, user_metadata: {} },
    } });
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204 });
    if (url.pathname === '/rest/v1/rpc/read_records_v1') return route.fulfill({ json: { records: [] } });
    if (url.pathname === '/rest/v1/rpc/export_account_records_v1') return route.fulfill({ json: {
      account_id: uid, records: [], legacy: [], metrics: [], timings: [], health,
    } });
    if (url.pathname === '/rest/v1/rpc/save_health_record_v1') {
      expect(request.headers().authorization).toBe('Bearer mock-upload');
      sent.push(request.postDataJSON());
      const { kind, id, date, data } = request.postDataJSON().p_input;
      if (kind === 'activity') {
        await waitForProgress;
        return route.fulfill({ status: 409, json: { code: 'PT409', message: 'version_conflict' } });
      }
      health.push({ kind, id, date, data, version: 1 });
      return route.fulfill({ json: { version: 1 } });
    }
    unexpected.push(url.pathname);
    return route.abort();
  });

  const button = (name: string) => page.getByRole('button', { name, exact: true });
  await page.goto(site + '/#profile');
  await expect(button('내 데이터 관리')).toBeVisible();
  await page.evaluate(async date => {
    function seed(name: string, stores: Record<string, unknown[]>) {
      return new Promise<void>((resolve, reject) => {
        const opening = indexedDB.open(name);
        opening.onupgradeneeded = () => opening.result.createObjectStore('records', { keyPath: 'id' });
        opening.onerror = () => reject(opening.error);
        opening.onsuccess = () => {
          const db = opening.result;
          const tx = db.transaction(Object.keys(stores), 'readwrite');
          tx.oncomplete = () => resolve();
          tx.onabort = () => reject(tx.error);
          for (const [store, rows] of Object.entries(stores))
            for (const row of rows) tx.objectStore(store).put(row);
          db.close();
        };
      });
    }
    await seed('gains-guide-diary-v1', {
      bodies: [{ date, kind: 'weightOnly', weight: 70, age: 30, version: 5, note: 'private' }],
      days: [
        { date, activity: { steps: 0, water: 500, note: 'private' }, complete: true, version: 2 },
        { date: '2026-12-29', activity: {}, complete: true, version: 1 },
        { date: '2026-12-28', activity: { sleep: -5 }, version: 1 },
      ],
    });
    await seed('gains-guide-cardio-v1', { records: [
      { id: 'run', date, activity: '달리기', minutes: 30, heartRate: 130, gps: [1, 2], revision: 'private' },
      { id: 'bad', date, activity: '걷기', minutes: -2 },
    ] });
  }, date);
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('mock-password');
  await button('로그인').click();
  await expect(page.getByText('신체 측정 0건 · 하루 활동 1건 · 유산소 0건')).toBeVisible();
  await page.getByRole('switch', { name: '새 기록 자동 전송' }).click();
  const open = button('건강 기록 보내기');
  const dialog = page.getByRole('dialog', { name: '건강 기록 보내기' });
  const consent = dialog.getByRole('checkbox');
  const send = dialog.getByRole('button', { name: '3건 보내기' });
  await open.click();
  await expect(dialog).toContainText(email);
  await expect(dialog).toContainText('신체 측정 1건 · 하루 활동 1건 · 유산소 1건');
  await expect(send).toBeDisabled();
  await consent.check();
  await dialog.getByRole('button', { name: '취소' }).click();
  await open.click();
  await expect(consent).not.toBeChecked();
  await expect(send).toBeDisabled();
  await consent.check();
  await dialog.screenshot({ path: info.outputPath('health-consent.png') });
  expect(sent).toEqual([]);
  await send.click();
  try {
    await expect(page.getByText('건강 기록 전송 중… 1/3건')).toBeVisible();
    await expect(open).toBeDisabled();
  } finally {
    resume();
  }
  await expect(page.getByText('건강 기록 2건 저장 · 기존 또는 삭제된 기록 1건 건너뜀')).toBeVisible();
  await expect(page.getByText('신체 측정 1건 · 하루 활동 1건 · 유산소 1건')).toBeVisible();
  const input = { account_id: uid, consent: true, date, expected_version: 0 };
  expect(sent).toEqual([
    { p_input: { ...input, kind: 'body', id: date, data: { kind: 'weightOnly', weight: 70 } } },
    { p_input: { ...input, kind: 'activity', id: date, data: { steps: 0, water: 500 } } },
    { p_input: { ...input, kind: 'cardio', id: 'run', data: { activity: '달리기', minutes: 30, heartRate: 130 } } },
  ]);
  await button('로그아웃').click();
  await expect(open).toHaveCount(0);
  expect(unexpected).toEqual([]);
});
