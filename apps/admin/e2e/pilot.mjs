import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import { chromium, expect } from '@playwright/test';

const host = '127.0.0.1';
const password = randomBytes(24).toString('hex');
const executablePath = process.env.PLAYWRIGHT_EXECUTABLE_PATH;
const channel = process.env.PLAYWRIGHT_CHANNEL;
const timeout = 5_000;
expect.configure({ timeout });

const probe = createServer();
const port = await new Promise((resolve, reject) => {
  probe.once('error', reject);
  probe.listen(0, host, () => {
    const { port } = probe.address();
    probe.close(error => error ? reject(error) : resolve(port));
  });
});
const origin = new URL('http://' + host + ':' + port);
const systemEnvironment = Object.fromEntries([
  'SystemRoot', 'WINDIR', 'PATH', 'Path', 'TEMP', 'TMP', 'TMPDIR',
].filter(key => process.env[key] !== undefined).map(key => [key, process.env[key]]));
const server = spawn(process.execPath, ['--import', 'tsx', 'src/local.ts'], {
  cwd: new URL('../', import.meta.url),
  env: { ...systemEnvironment, ADMIN_DEMO_PORT: String(port), ADMIN_DEMO_PASSWORD: password },
  stdio: ['ignore', 'ignore', 'inherit'],
  windowsHide: true,
});
const closed = new Promise(resolve => server.once('close', (code, signal) => resolve({ code, signal })));
let startupError;
server.once('error', error => { startupError = error; });
let browser;

async function waitForServer() {
  const deadline = Date.now() + 15_000;
  while (Date.now() < deadline) {
    if (startupError) throw startupError;
    if (server.exitCode !== null) throw new Error('관리자 데모 서버 시작 실패');
    const response = await fetch(origin, {
      redirect: 'error',
      signal: AbortSignal.timeout(1_000),
    }).catch(() => null);
    if (response) {
      assert.equal(response.status, 401, '인증 없이 관리자 페이지에 접근할 수 없어야 합니다.');
      assert.match(response.headers.get('www-authenticate') ?? '', /^Basic /i);
      return;
    }
    await delay(100);
  }
  throw new Error('관리자 데모 서버 시작 시간 초과');
}

async function assertFits(page, width) {
  assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
  for (const link of await page.getByRole('navigation').getByRole('link').all()) {
    const box = await link.boundingBox();
    assert.ok(box && box.x >= 0 && box.x + box.width <= width, '관리 메뉴가 화면 너비를 넘었습니다.');
  }
}

try {
  await waitForServer();
  await Promise.all(['/admin.css', '/admin.js', '/api/dashboard', '/api/actions'].map(async path => {
    const response = await fetch(new URL(path, origin), {
      method: path === '/api/actions' ? 'POST' : 'GET',
      redirect: 'error',
      signal: AbortSignal.timeout(timeout),
    });
    assert.equal(response.status, 401, path + '에 관리자 인증이 필요합니다.');
    await response.body?.cancel();
  }));
  browser = await chromium.launch(executablePath ? { executablePath } : channel ? { channel } : {});
  const context = await browser.newContext({
    httpCredentials: { username: 'admin', password, origin: origin.origin },
    serviceWorkers: 'block',
    viewport: { width: 1440, height: 980 },
  });
  context.setDefaultTimeout(timeout);
  const blockedRequests = [];
  await context.route('**/*', route => {
    const target = new URL(route.request().url());
    if (target.origin === origin.origin) return route.continue();
    blockedRequests.push(target.origin);
    return route.abort('blockedbyclient');
  });
  await context.routeWebSocket('**/*', route => {
    blockedRequests.push(new URL(route.url()).origin);
    route.close();
  });
  const page = await context.newPage();
  const pageErrors = [];
  page.on('pageerror', error => pageErrors.push(error.message));
  const menu = page.getByRole('navigation');
  const open = label => menu.getByRole('link', { name: label, exact: true }).click();
  const button = label => page.getByRole('button', { name: label, exact: true });
  const dialog = page.getByRole('dialog');
  const confirm = label => dialog.getByRole('button', { name: label, exact: true }).click();
  const heading = label => page.getByRole('heading', { name: label, exact: true });
  const notice = message => page.getByRole('status').filter({ hasText: message });

  await page.goto(origin.href, { waitUntil: 'domcontentloaded' });
  await expect(heading('오늘 기록 활동')).toBeVisible();
  await expect(page.getByText('합성 데이터', { exact: true })).toBeVisible();
  await assertFits(page, 1440);

  await open('사용자 관리');
  await expect(heading('사용자 목록')).toBeVisible();
  const alias = await page.getByRole('row').nth(1).getByRole('cell').first().innerText();
  const search = page.getByLabel('별칭 또는 사용자 ID', { exact: true });
  await search.fill(alias);
  await button('검색').click();
  await page.getByRole('link', { name: '상세 보기', exact: true }).first().click();
  await expect(heading('사용자 상세')).toBeVisible();

  await button('계정 정지').click();
  await confirm('계정 정지');
  await expect(button('정지 해제')).toBeVisible();
  await button('정지 해제').click();
  await confirm('정지 해제');
  await expect(button('계정 정지')).toBeVisible();

  await page.setViewportSize({ width: 390, height: 844 });
  await open('요청함');
  await expect(heading('요청 목록')).toBeVisible();
  await assertFits(page, 390);
  const ticketType = page.getByLabel('요청 유형');
  await ticketType.selectOption('feedback');
  await button('처리 완료').first().click();
  await confirm('처리 완료');
  await expect(notice('문의를 처리 완료로 표시했습니다.')).toBeVisible();

  await ticketType.selectOption('deletion');
  await button('계정 삭제').first().click();
  await confirm('계정 삭제');
  await expect(dialog).toBeVisible();
  await confirm('취소');
  await expect(dialog).toHaveCount(0);
  await button('계정 삭제').first().click();
  await dialog.getByLabel('계정 삭제를 확인했습니다', { exact: true }).check();
  await confirm('계정 삭제');
  await expect(notice('계정 삭제를 처리했습니다.')).toBeVisible();
  await page.getByLabel('처리 상태').selectOption('resolved');
  await expect(page.getByRole('cell', { name: '완료', exact: true }).first()).toBeVisible();

  await open('공지사항');
  await button('공지 작성').click();
  const announcement = '<b>합성 공지</b>';
  await dialog.getByLabel('제목', { exact: true }).fill(announcement);
  await dialog.getByLabel('본문', { exact: true }).fill('합성 본문');
  await confirm('공지 저장');
  const row = page.getByRole('row').filter({ hasText: announcement });
  await expect(row.getByRole('cell', { name: announcement, exact: true })).toBeVisible();
  await row.getByRole('button', { name: '수정', exact: true }).click();
  await dialog.getByLabel('공개', { exact: true }).check();
  await confirm('공지 저장');
  await expect(row.getByRole('cell', { name: '공개', exact: true })).toBeVisible();

  await open('처리 기록');
  await expect(page.getByRole('cell', { name: '공지 저장', exact: true }).first()).toBeVisible();
  await expect(page.getByRole('cell', { name: '계정 삭제', exact: true }).first()).toBeVisible();

  for (const [label, title] of [['식품 DB', '결과 없음 합계'], ['오류 모니터링', 'API 응답']]) {
    await open(label);
    await expect(heading(title)).toBeVisible();
    await assertFits(page, 390);
  }
  await page.setViewportSize({ width: 320, height: 640 });
  await open('대시보드');
  await expect(heading('오늘 기록 활동')).toBeVisible();
  await assertFits(page, 320);
  assert.deepEqual(pageErrors, [], '브라우저에서 처리되지 않은 오류가 발생했습니다.');
  assert.deepEqual(blockedRequests, [], '외부 요청이 발생했습니다.');
  console.log('관리자 파일럿 UI 통과 (인증, 1440/390/320px, 계정·요청·공지·감사 기록)');
} finally {
  try {
    await browser?.close();
  } finally {
    server.kill();
    await closed;
  }
}
