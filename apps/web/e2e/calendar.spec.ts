import { expect, test, type Page } from '@playwright/test';

test.skip(process.env.TEST_MOCK_SOCIAL !== '1', 'Requires an isolated personal build');
test.use({ serviceWorkers: 'block' });

async function openCalendar(page: Page, baseURL?: string, partialConsent = false) {
  const site = new URL(baseURL ?? '');
  expect(site.protocol).toBe('http:');
  expect(site.hostname).toBe('127.0.0.1');
  const outside: string[] = [];
  const calls: string[] = [];
  const today = await page.evaluate(() => new Intl.DateTimeFormat('sv-SE').format(new Date()));
  const scope = ['calendar.calendarlist.readonly', 'calendar.events.readonly']
    .map(item => 'https://www.googleapis.com/auth/' + item).join(' ');
  const headers = {
    'access-control-allow-origin': site.origin,
    'access-control-allow-methods': 'GET, OPTIONS',
    'access-control-allow-headers': 'authorization, apikey, content-type',
  };
  await page.context().routeWebSocket('**/*', ws => ws.close());
  await page.context().route('**/*', async route => {
    const req = route.request();
    const u = new URL(req.url());
    if (u.origin === site.origin) return route.continue();
    if (u.pathname === '/auth/v1/settings' &&
      ['https://ckueipwreznrmwiuuegk.supabase.co', 'https://api.example.test'].includes(u.origin)) {
      return route.fulfill({ headers, json: { external: { google: true } } });
    }
    if (u.href === 'https://accounts.google.com/gsi/client') {
      return route.fulfill({ contentType: 'application/javascript', body: `
        window.google = { accounts: { oauth2: { initTokenClient(options) {
          return { requestAccessToken() {
            if (options.scope !== ${JSON.stringify(scope)} || options.include_granted_scopes !== false)
              return options.error_callback();
            options.callback({ access_token: 'fixture-calendar',
              scope: ${partialConsent} ? options.scope.split(' ')[0] : options.scope });
          } };
        } } } };
      ` });
    }
    if (u.origin === 'https://www.googleapis.com') {
      if (req.method() === 'OPTIONS') return route.fulfill({ headers, status: 204 });
      if (req.method() === 'GET' && req.headers().authorization === 'Bearer fixture-calendar') {
        if (u.pathname === '/calendar/v3/users/me/calendarList') {
          calls.push('list');
          return route.fulfill({ headers, json: { items: [
            { id: 'other', summary: '개인' }, { id: 'training', summary: '운동', primary: true },
          ] } });
        }
        if (u.pathname === '/calendar/v3/calendars/training/events' &&
          u.searchParams.get('singleEvents') === 'true' && u.searchParams.has('timeMin') && u.searchParams.has('timeMax')) {
          if (!u.searchParams.has('pageToken')) {
            calls.push('empty-page');
            return route.fulfill({ headers, json: { items: [], nextPageToken: 'mock-next' } });
          }
          expect(u.searchParams.get('pageToken')).toBe('mock-next');
          calls.push('events');
          return route.fulfill({ headers, json: { items: [{
            id: 'fixture', iCalUID: 'mock-plan', summary: '하체 계획',
            description: '백 스쿼트 60kg 3세트 8회', start: { date: today },
          }] } });
        }
      }
    }
    outside.push(u.origin + u.pathname);
    return route.abort();
  });
  await page.goto('/#profile');
  const button = (name: string) => page.getByRole('button', { name, exact: true });
  await button('일정 가져오기').click();
  return { button, today, calls, outside, sheet: page.getByRole('dialog') };
}

test.describe('캘린더 기본 조회 기간', () => {
  test.use({ timezoneId: 'Asia/Seoul' });

  test('과거 프로필에서도 창을 연 현지 날짜부터 7일 뒤까지 조회하고 직접 변경할 수 있다', async ({ page, baseURL }) => {
    await page.clock.setFixedTime(new Date('2026-12-30T00:15:00+09:00'));
    const { button, sheet, outside } = await openCalendar(page, baseURL);
    const start = sheet.getByLabel('시작일');
    const end = sheet.getByLabel('종료일');
    await expect(start).toHaveValue('2026-12-30');
    await expect(end).toHaveValue('2027-01-06');
    await sheet.getByRole('button', { name: '닫기' }).click();
    await button('이전 날짜').click();
    await expect(page.getByLabel('프로필 날짜')).toHaveValue('2026-12-29');
    await page.clock.setFixedTime(new Date('2026-12-31T00:15:00+09:00'));
    await button('일정 가져오기').click();
    await expect(start).toHaveValue('2026-12-31');
    await expect(end).toHaveValue('2027-01-07');
    await start.fill('2026-12-29');
    await end.fill('2027-01-01');
    await button('Google 캘린더 연결').click();
    await expect(sheet.getByRole('combobox')).toHaveValue('training');
    await expect(start).toHaveValue('2026-12-29');
    await expect(end).toHaveValue('2027-01-01');
    expect(outside).toEqual([]);
  });
});

test('Google 캘린더에서 읽은 계획을 저장하고 오늘 운동으로 시작한다', async ({ page, baseURL }) => {
  const { button, calls, outside, sheet } = await openCalendar(page, baseURL);
  await button('Google 캘린더 연결').click();
  await expect(sheet.getByRole('combobox')).toHaveValue('training');
  await button('일정 조회').click();
  await sheet.getByRole('button', { name: /하체 계획/ }).click();
  await expect(sheet.getByLabel('백 스쿼트 3세트 횟수')).toHaveValue('8');
  await button('운동 계획 저장').click();
  await expect(button('오늘 운동으로 시작')).toBeVisible();
  await page.reload();
  await button('오늘 운동으로 시작').click();
  await expect(page).toHaveURL(/#workout$/);
  await expect(page.getByLabel('백 스쿼트 1세트 중량')).toHaveValue('60');
  await expect(page.getByLabel('백 스쿼트 3세트 횟수')).toHaveValue('8');
  await expect(page.getByLabel('1세트 완료', { exact: true })).toHaveAttribute('aria-pressed', 'false');
  expect(calls).toEqual(['list', 'empty-page', 'events']);
  expect(await page.evaluate(() => /fixture-calendar|mock-plan|하체 계획/.test(
    JSON.stringify([localStorage, sessionStorage])))).toBe(false);
  expect(outside).toEqual([]);
});

test('캘린더 읽기 권한이 일부만 승인되면 일정 조회를 막고 파일 선택을 유지한다', async ({ page, baseURL }) => {
  const { button, calls, outside, sheet } = await openCalendar(page, baseURL, true);
  await button('Google 캘린더 연결').click();
  await expect(sheet.getByRole('status')).toContainText('읽기 권한');
  await expect(button('일정 조회')).toHaveCount(0);
  await expect(sheet.locator('input[type=file]')).toBeEnabled();
  expect(calls).toEqual([]);
  expect(outside).toEqual([]);
});

test('ICS 완료 기록을 리포트에 한 번만 저장한다', async ({ page, baseURL }) => {
  const { button, today, calls, outside, sheet } = await openCalendar(page, baseURL);
  const buffer = Buffer.from([
    'BEGIN:VCALENDAR', 'VERSION:2.0', 'BEGIN:VEVENT', 'UID:mock-done',
    'DTSTART;VALUE=DATE:' + today.replaceAll('-', ''), 'SUMMARY:하체 완료',
    'DESCRIPTION:백 스쿼트 67kg 1세트 9회', 'END:VEVENT', 'END:VCALENDAR', '',
  ].join('\r\n'));
  async function save() {
    await sheet.locator('input[type=file]').setInputFiles({ name: 'workout.ics', mimeType: 'text/calendar', buffer });
    await sheet.getByRole('button', { name: /하체 완료/ }).click();
    await sheet.getByRole('checkbox', { name: /실제로 수행/ }).check();
    await button('완료 기록 저장').click();
  }
  await save();
  await expect(page.getByText('리포트에 완료 기록을 저장했어요.')).toBeVisible();
  await page.reload();
  await button('일정 가져오기').click();
  await save();
  await expect(sheet.getByText('이미 가져온 일정이에요.')).toBeVisible();
  await sheet.getByRole('button', { name: '닫기', exact: true }).click();
  await button('리포트').click();
  await expect(page.getByText('67kg × 9회', { exact: true })).toHaveCount(1);
  expect(calls).toEqual([]);
  expect(outside).toEqual([]);
});
