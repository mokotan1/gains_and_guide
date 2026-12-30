import { createHash } from 'node:crypto';
import { expect, test, type Page, type Route } from '@playwright/test';

// Run only with a personal build served locally. Never forward a non-loopback
// request, even if an SDK changes endpoint or a fixture is incomplete.
const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
const project = process.env.TEST_MOCK_WORKER === '1'
  ? 'https://api.example.test'
  : 'https://ckueipwreznrmwiuuegk.supabase.co';
const attemptKey = process.env.TEST_MOCK_WORKER === '1'
  ? 'gg-records-login-v1:' + project
  : 'gg-records-login-v1';
const redirect = site + '/?records_login=1';
const providers = [
  ['google', 'Google 계정으로 로그인', 'https://accounts.google.com/o/oauth2/v2/auth', 'demo@example.invalid'],
  ['kakao', '카카오 로그인', 'https://kauth.kakao.com/oauth/authorize', '카카오 계정 · 12345678'],
  ['custom:naver', '네이버 로그인', 'https://nid.naver.com/oauth2/authorize', '아침 산책'],
  ['custom:naver', '네이버 로그인', 'https://nid.naver.com/oauth2/authorize', '네이버 계정'],
] as const;

test.skip(process.env.TEST_MOCK_SOCIAL !== '1', 'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

test('공개 가입 없이 기존 계정 로그인, 인증 메일 재발송과 만료 링크 안내', async ({page}) => {
  let signups = 0, resend = 0;
  await page.context().route('**/*', route => {
    const u = new URL(route.request().url());
    if (u.origin === site) return route.continue();
    if (u.origin !== project) return route.abort();
    if (u.pathname === '/auth/v1/settings') return route.fulfill({json:{external:{email:true}}});
    if (u.pathname === '/auth/v1/signup') signups++;
    if (u.pathname === '/auth/v1/token') {
      expect(u.searchParams.get('grant_type')).toBe('password');
      return route.fulfill({status:403,json:{error_code:'signup_disabled',message:'restricted'}});
    }
    if (u.pathname !== '/auth/v1/resend') return route.abort();
    expect(u.searchParams.get('redirect_to')).toBe(site+'/?records_confirm=1');
    expect(route.request().postDataJSON().email).toBe('demo@example.invalid');
    if (++resend === 1) return route.fulfill({status:403,json:{error_code:'email_address_not_authorized',message:'restricted'}});
    if (resend === 2) return route.fulfill({status:429,json:{message:'limit'}});
    return route.fulfill({json:{}});
  });
  await page.goto('/#profile');
  await expect(page.locator('.account')).toContainText('초대로만');
  await expect(page.getByRole('button',{name:/가입|계정 만들기|인증 메일 받기/})).toHaveCount(0);
  await expect(page.getByRole('button',{name:'비밀번호 설정·재설정'})).toBeVisible();
  await page.locator('input[name=email]').fill('demo@example.invalid');
  await page.locator('input[name=password]').fill('demo-password');
  await page.getByRole('button',{name:'로그인',exact:true}).click();
  await expect(page.locator('.auth-note')).toContainText('초대');
  await expect(page.locator('input[name=password]')).toHaveValue('');
  for (const text of ['발송 설정','요청 한도','스팸함']) {
    await page.getByText('인증 메일 재발송').click();
    await expect(page.locator('.auth-note')).toContainText(text);
  }
  for (const [suffix,text] of [['&code=mock','인증 링크를 열었어요'],['&code=mock&code=second','만료'],['#error_code=otp_expired','만료']]) {
    await page.goto('/?records_confirm=1'+suffix);
    await expect(page.getByText(text,{exact:false})).toBeVisible();
    await expect(page).toHaveURL(site+'/?records_confirm=1');
    if (suffix === '&code=mock') {
      await page.reload();
      await expect(page).toHaveURL(site+'/#profile');
      await expect(page.locator('input[name=email]')).toBeVisible();
    }
  }
  await page.getByText('로그인으로 돌아가기').click();
  await expect(page.locator('input[name=email]')).toBeVisible();
  expect(signups).toBe(0);
});

test('초대 링크의 토큰을 저장하지 않고 초대 주소로 비밀번호 설정 메일을 요청한다', async ({page}) => {
  const requests: string[] = [];
  await page.context().route('**/*', route => {
    const req = route.request();
    const u = new URL(req.url());
    if (u.origin === site) return route.continue();
    if (u.origin !== project) return route.abort();
    requests.push(u.pathname);
    if (u.pathname !== '/auth/v1/recover') return route.abort();
    expect(u.searchParams.get('redirect_to')).toBe(site+'/?records_recovery=1');
    expect(req.postDataJSON()).toMatchObject({email:'invited@example.invalid',code_challenge_method:'s256'});
    return route.fulfill({json:{}});
  });
  for (const path of ['/', '/?records_confirm=1']) {
    await page.goto(path+'#access_token=invite-access&refresh_token=invite-refresh&type=invite');
    await expect(page.getByText(/초대받은 이메일/)).toBeVisible();
    await expect(page).toHaveURL(site+'/?records_reset=1');
    expect(await page.evaluate(() => /invite-access|invite-refresh/.test(
      JSON.stringify([localStorage,sessionStorage])))).toBe(false);
  }
  await page.locator('input[name=email]').fill('invited@example.invalid');
  await page.getByRole('button',{name:'비밀번호 설정 메일 받기'}).click();
  await expect(page.getByText(/최신 링크/)).toBeVisible();
  expect(requests).toEqual(['/auth/v1/recover']);
});

for (const [id, button, providerUrl, label] of providers) {
  const missingNickname = id === 'custom:naver' && label === '네이버 계정';
  test(button + (missingNickname ? ' (별명 없음)' : '') + ' · PKCE 복귀, 표시, 로그아웃', async ({ page }, info) => {
    let challenge = '', exchanges = 0, reads = 0;
    let nicknameRequests = 0;
    const outside: string[] = [];
    await page.context().route('**/*', async route => {
      const req = route.request();
      const u = new URL(req.url());
      if (u.origin === site) return route.continue();
      if (u.origin + u.pathname === providerUrl) {
        expect(u.searchParams.has('auth_type')).toBe(false);
        expect(u.searchParams.has('prompt')).toBe(false);
        if (id === 'custom:naver')
          expect(u.searchParams.getAll('scope')).toEqual(['openid profile']);
        if (id === 'kakao') expect(u.searchParams.getAll('scope')).toEqual(['']);
        expect(req.headers().apikey).toBeUndefined();
        expect(req.headers().authorization).toBeUndefined();
        return route.fulfill({ contentType: 'text/html', body:
          '<script>location.replace("' + redirect + '&code=mock-code")</script>' });
      }
      if (u.origin === project) {
        if (u.pathname === '/auth/v1/settings') {
          return route.fulfill({ json: {external: {email:true, google:true, kakao:true}} });
        }
        if (u.pathname === '/auth/v1/authorize') {
          const q = u.searchParams;
          expect(q.getAll('provider')).toEqual([id]);
          expect(q.has('auth_type')).toBe(false);
          expect(q.has('prompt')).toBe(false);
          expect(q.get('redirect_to')).toBe(redirect);
          expect(q.get('code_challenge_method')).toBe('s256');
          expect(q.getAll('scope')).toEqual(id === 'kakao' ? [''] : []);
          expect(q.getAll('scopes')).toEqual(id === 'custom:naver' ? ['openid profile'] : []);
          if (req.isNavigationRequest()) expect(q.get('code_challenge')).toBe(challenge);
          else challenge = q.get('code_challenge')!;
          const target = new URL(providerUrl);
          target.search = new URLSearchParams({
            response_type:'code', client_id:'fixture', state:'fixture',
            redirect_uri:project+'/auth/v1/callback',
            ...(id === 'kakao' && { scope: '' }),
            ...(id === 'custom:naver' && { scope: 'openid profile' }),
          }).toString();
          if (id === 'google' || (missingNickname && info.project.name === 'desktop'))
            return route.fulfill({json: {url:target.href}});
          // GoTrue ordinarily returns 302. A manual fetch sees an opaque
          // redirect. The subsequent top-level request must use the same PKCE challenge.
          if (req.isNavigationRequest()) {
            expect(q.has('skip_http_redirect')).toBe(false);
            return route.fulfill({contentType:'text/html', body:
              '<script>location.replace(' + JSON.stringify(target.href) + ')</script>'});
          }
          return route.fulfill({status:302,headers:{location:target.href}});
        }
        if (u.pathname === '/auth/v1/token') {
          exchanges++;
          const body = req.postDataJSON();
          expect(u.searchParams.get('grant_type')).toBe('pkce');
          expect(body.auth_code).toBe('mock-code');
          expect(createHash('sha256').update(body.code_verifier).digest('base64url')).toBe(challenge);
          return route.fulfill({json: {
            access_token:'synthetic-access',refresh_token:'synthetic-refresh',
            provider_token:'synthetic-provider',expires_in:3600,token_type:'bearer',
            user:{id:'12345678-1111-4111-8111-111111111111',
              email:id === 'google' ? label : id === 'custom:naver' ? 'private@example.invalid' : '',
              app_metadata:{provider:id},user_metadata:id === 'custom:naver' ? {
                name:'실명',sub:'synthetic-subject',preferred_username:'synthetic-subject',
                ...(process.env.TEST_MOCK_WORKER === '1' && !missingNickname &&
                  {nickname:'아침 산책'}),
              } : {}},
          }});
        }
        if (u.pathname === '/functions/v1/naver-nickname') {
          nicknameRequests++;
          expect(id).toBe('custom:naver');
          expect(req.headers().authorization).toBe('Bearer synthetic-access');
          expect(req.postDataJSON()).toEqual({provider_token:'synthetic-provider'});
          if (missingNickname) return route.fulfill({status:204});
          return route.fulfill({json:{nickname:'  아침   산책  '}});
        }
        if (u.pathname === '/rest/v1/rpc/export_account_records_v1') {
          reads++;
          return route.fulfill({json:{account_id:'12345678-1111-4111-8111-111111111111',records:[],legacy:[],metrics:[],timings:[]}});
        }
        if (u.pathname === '/rest/v1/rpc/read_records_v1') {
          reads++;
          return route.fulfill({json:{records:[]}});
        }
        if (u.pathname === '/auth/v1/logout') return route.fulfill({status:204});
      }
      outside.push(u.host + u.pathname);
      return route.abort();
    });
    await page.goto('/#profile');
    await expect(page.locator('.social-logins button')).toHaveCount(3);
    if (id === 'google') await page.locator('.account').screenshot({path:info.outputPath('social.png')});
    await page.getByRole('button',{name:button,exact:true}).click();
    await expect(page.locator('.account-user b')).toHaveText(label);
    const connect = page.getByRole('button',{name:'네이버 별명 연결',exact:true});
    await expect(connect).toHaveCount(0);
    await expect(page).toHaveURL(site+'/#profile');
    await expect.poll(() => reads).toBeGreaterThan(0);
    expect(exchanges).toBe(1);
    const firstReads = reads;
    await page.reload();
    await expect(page.locator('.account-user b')).toHaveText(label);
    await expect.poll(() => reads).toBeGreaterThan(firstReads);
    expect(exchanges).toBe(1);
    expect(nicknameRequests).toBe(id === 'custom:naver' && process.env.TEST_MOCK_WORKER !== '1' ? 1 : 0);
    if (id === 'custom:naver')
      await page.locator('.account-user').screenshot({path: info.outputPath(missingNickname ? 'naver-fallback.png' : 'naver-name.png')});
    await expect(connect).toHaveCount(0);
    // Test only presence of synthetic markers, never return storage contents.
    const retained = await page.evaluate(() => ({
      permanent: /synthetic-|gg-records-login|mock-code/.test(JSON.stringify(localStorage)),
      extra: /synthetic-|gg-records-login|mock-code/.test(JSON.stringify(sessionStorage)),
    }));
    expect(retained).toEqual({permanent:false, extra:false});
    const other = await page.context().newPage();
    await other.goto('/#profile');
    await expect(other.getByRole('button',{name:button,exact:true})).toBeVisible();
    await other.close();
    await page.getByRole('button',{name:'로그아웃'}).click();
    await expect(page.getByRole('button',{name:button,exact:true})).toBeVisible();
    await page.reload();
    await expect(page.getByRole('button',{name:button,exact:true})).toBeVisible();
    await expect(page.locator('.account-user')).toHaveCount(0);
    expect(outside).toEqual([]);
  });
}

test('미설정, 오류, 중복 콜백에서는 이메일 로그인 유지', async ({page}) => {
  let tokens = 0;
  await page.context().route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin === site) return route.continue();
    if (url.origin === project && url.pathname === '/auth/v1/settings')
      return route.fulfill({json:{external:{email:true,google:false,kakao:false,'custom:naver':false}}});
    if (url.pathname === '/auth/v1/token') tokens++;
    return route.abort();
  });
  await page.goto('/#profile');
  const login = page.getByRole('button',{name:'로그인',exact:true});
  await expect(login).toBeVisible();
  await expect(page.locator('.social-logins')).toHaveCount(0);
  for (const [suffix, message] of [
    ['&code=mock&code=duplicate','올바르지'],
    ['#error=access_denied','취소'],
    ['&error=access_denied&error_code=signup_disabled','초대'],
    ['#error=server_error&error_code=signup_disabled','초대'],
    ['&error=server_error&error_description=private-test','이용 권한'],
    ['&error=invalid_request&error_code=bad_oauth_state','다시 시작'],
    ['#error=invalid_request&error_code=bad_oauth_state','다시 시작'],
    ['&code=replayed','만료'],
  ]) {
    if (!suffix.includes('replayed')) await page.evaluate(key => {
      sessionStorage.setItem(key,JSON.stringify({
        provider:'kakao',created:Date.now(),verifier:'fixture',
      }));
    }, attemptKey);
    await page.goto(redirect+suffix);
    await expect(page.locator('.auth-note')).toContainText(message);
    await expect(page.locator('.account')).not.toContainText('private-test');
    await expect(page).toHaveURL(site+'/#profile');
    await expect(login).toBeVisible();
  }
  expect(tokens).toBe(0);
});

test('네이버 설정이 없어도 외부 오류 페이지로 이동하지 않는다', async ({page}) => {
  let requests = 0;
  await page.context().route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin === site) return route.continue();
    if (url.origin === project && url.pathname === '/auth/v1/settings')
      return route.fulfill({json:{external:{email:true,google:false,kakao:false}}});
    if (url.origin === project && url.pathname === '/auth/v1/authorize') {
      requests++;
      return route.fulfill({status:400,json:{error_code:'validation_failed'}});
    }
    return route.abort();
  });
  await page.goto('/#profile');
  await page.getByRole('button',{name:'네이버 로그인'}).click();
  await expect(page.locator('.auth-note')).toContainText('네이버 로그인 설정');
  await expect(page).toHaveURL(site+'/#profile');
  await expect(page.getByRole('button',{name:'로그인',exact:true})).toBeEnabled();
  expect(requests).toBe(1);
  expect(await page.evaluate(key => sessionStorage.getItem(key), attemptKey)).toBeNull();
});

test('이메일 세션 갱신 후 새로고침, 만료 거절과 손상된 세션 정리', async ({ page }) => {
  const slot = 'gg-records-session-v1:' + project;
  let signIns = 0, refreshes = 0, reads = 0;
  const email = 'session@example.invalid';
  await page.context().route('**/*', async route => {
    const req = route.request();
    const u = new URL(req.url());
    if (u.origin === site) return route.continue();
    if (u.origin !== project) return route.abort();
    if (u.pathname === '/auth/v1/settings') {
      return route.fulfill({json:{external:{email:true,'custom:naver':false}}});
    }
    if (u.pathname === '/auth/v1/token') {
      if (u.searchParams.get('grant_type') === 'refresh_token') {
        refreshes++;
        if (refreshes > 1) {
          return route.fulfill({status:400,json:{error_code:'refresh_token_not_found',msg:'expired fixture'}});
        }
      } else {
        expect(u.searchParams.get('grant_type')).toBe('password');
        signIns++;
      }
      return route.fulfill({json:{
        access_token:'fixture-session-'+refreshes, refresh_token:'fixture-renew-'+refreshes,
        expires_in:3600, token_type:'bearer',
        user:{id:'12345678-1111-4111-8111-111111111111',email,app_metadata:{provider:'email'}},
      }});
    }
    if (u.pathname === '/rest/v1/rpc/read_records_v1') {
      reads++;
      return route.fulfill({json:{records:[]}});
    }
    return route.abort();
  });
  await page.goto('/#profile');
  const login = page.getByRole('button',{name:'로그인',exact:true});
  const account = page.locator('.account-user b');
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill('synthetic-password');
  await login.click();
  await expect(account).toHaveText(email);
  await page.reload();
  await expect(account).toHaveText(email);
  expect(signIns).toBe(1);
  expect(refreshes).toBe(0);

  // Only edit the synthetic fixture in this test's fresh isolated context.
  const expireFixture = () => page.evaluate(key => {
    window.addEventListener('pagehide', () => {
      const previous = JSON.parse(sessionStorage.getItem(key)!);
      if (previous.user.email !== 'session@example.invalid') throw Error('Wrong fixture');
      sessionStorage.setItem(key, JSON.stringify({...previous, expires_at:1}));
    }, {once:true});
  }, slot);
  await expireFixture();
  await page.reload();
  await expect(account).toHaveText(email);
  expect(refreshes).toBe(1);
  await page.reload();
  await expect(account).toHaveText(email);
  expect(refreshes).toBe(1);
  await expireFixture();
  await page.reload();
  await expect(login).toBeVisible();
  expect(refreshes).toBe(2);
  expect(await page.evaluate(key => sessionStorage.getItem(key) === null, slot)).toBe(true);

  const before = reads;
  await page.evaluate(key => sessionStorage.setItem(key, '{broken'), slot);
  await page.reload();
  await expect(login).toBeVisible();
  await expect(account).toHaveCount(0);
  expect(await page.evaluate(key => sessionStorage.getItem(key) === null, slot)).toBe(true);
  expect(reads).toBe(before);
  expect(signIns).toBe(1);
  expect(refreshes).toBe(2);
});

for (const reason of ['logout', '401', '403', 'late', 'write401', 'write403'] as const) {
  const title = reason === 'late' ? '이전 계정의 늦은 401은 새 로그인을 해제하지 않는다'
    : '연결 탭의 계정 기록만 해제 · ' + reason;
  test(title, async ({ page, context }) => {
    let signIns = 0, status = 200, failedReads = 0;
    let delayNext = false;
    const held: Route[] = [];
    const first = 'first@example.invalid';
    const second = 'second@example.invalid';
    await context.route('**/*', route => {
      const request = route.request();
      const url = new URL(request.url());
      if (url.origin === site) return route.continue();
      if (url.origin !== project) return route.abort();
      if (url.pathname === '/auth/v1/settings')
        return route.fulfill({json:{external:{email:true,'custom:naver':false}}});
      if (url.pathname === '/auth/v1/token') {
        signIns++;
        const email = request.postDataJSON().email;
        return route.fulfill({json:{
          access_token: 'fixture-access-' + signIns, refresh_token: 'fixture-refresh-' + signIns,
          token_type: 'bearer', expires_in: 3600,
          user: {id: email === first ? 'fixture-a' : 'fixture-b', email, app_metadata:{provider:'email'}},
        }});
      }
      if (url.pathname === '/auth/v1/logout') {
        if (status !== 200 || reason.startsWith('write')) return route.abort();
        return route.fulfill({status:204});
      }
      if (url.pathname === '/rest/v1/rpc/save_record_v1' && reason.startsWith('write')) {
        return route.fulfill({status:Number(reason.slice(5)), json:{message:'fixture rejection'}});
      }
      if (url.pathname !== '/rest/v1/rpc/read_records_v1') return route.abort();
      if (delayNext) {
        delayNext = false;
        held.push(route);
        return;
      }
      if (status !== 200) {
        failedReads++;
        return route.fulfill({status, json:{message:'fixture rejection'}});
      }
      return route.fulfill({json:{records:[
        {kind:'goal',id:'goal',date:'1970-01-01',version:1,
          data:{mode:'fixed',factor:1.2,deficit:0,fixed:2147}},
      ]}});
    });
    const label = (p: Page) => p.locator('.account-user b');
    const target = (p: Page) => p.locator('.profile-targets');
    const login = async (p: Page, email: string) => {
      if (p.url() === 'about:blank') await p.goto('/#profile');
      await p.locator('input[name=email]').fill(email);
      await p.locator('input[name=password]').fill('synthetic-password');
      await p.getByRole('button',{name:'로그인', exact:true}).click();
      await expect(label(p)).toHaveText(email);
      await expect(target(p)).toContainText(/2,?147 kcal/);
    };
    if (reason.startsWith('write')) {
      await page.goto('/');
      await page.getByLabel('백 스쿼트 1세트 중량').fill('35');
      await page.getByLabel('백 스쿼트 1세트 횟수').fill('5');
      await page.getByLabel('1세트 완료').click();
      await page.getByRole('button', {name:'운동 저장'}).click();
      await expect(page.getByText('35kg × 5회')).toBeVisible();
      await page.getByRole('button', {name:'프로필', exact:true}).click();
      await login(page, first);
      await page.getByRole('button', {name:/기록 비교/}).click();
      await page.locator('.sync-record').getByText('계정에 보내기').click();
      await page.locator('.sync-review').getByText('1건 보내기').click();
      await expect(page.locator('input[name=email]')).toBeVisible();
      await expect(target(page)).not.toContainText(/2,?147 kcal/);
      await page.reload();
      await expect(page.locator('input[name=email]')).toBeVisible();
      await page.getByRole('button', {name:'리포트', exact:true}).click();
      await expect(page.getByText('35kg × 5회')).toBeVisible();
      return;
    }
    await login(page, first);
    await page.reload();
    await expect(target(page)).toContainText(/2,?147 kcal/);
    const retry = () => page.evaluate(() => window.dispatchEvent(new Event('online')));
    if (reason === 'late') {
      delayNext = true;
      await expect.poll(async () => { await retry(); return held.length; }).toBe(1);
      await page.getByRole('button',{name:'로그아웃'}).click();
      await login(page, second);
      const finished = page.waitForEvent('requestfinished', req => req === held[0].request());
      await held[0].fulfill({status:401, json:{message:'old fixture'}});
      await finished;
      await page.reload();
      await expect(label(page)).toHaveText(second);
      await expect(target(page)).toContainText(/2,?147 kcal/);
      return;
    }
    const opening = page.waitForEvent('popup');
    await page.evaluate(() => { window.open('about:blank', '_blank'); });
    const copy = await opening;
    // Check before app scripts could remove an inherited token.
    expect(await copy.evaluate(() => /fixture-access|fixture-refresh|first@example/.test(
      JSON.stringify(sessionStorage)))).toBe(false);
    await copy.goto('/#profile');
    await expect(copy.locator('input[name=email]')).toBeVisible();
    await copy.reload();
    await expect(copy.locator('input[name=email]')).toBeVisible();

    // Independently model an already-linked document resuming the same login.
    // Only the fixture's opaque marker is shared. No real credential is read.
    await copy.evaluate(project => {
      const prefix = 'gg-records-active:' + project + ':';
      const marker = Object.keys(localStorage).find(key => key.startsWith(prefix));
      if (!marker) throw Error('Missing fixture login');
      sessionStorage.setItem('gg-records-session-v1:' + project, JSON.stringify({
        group:marker.slice(prefix.length), savedAt:Date.now(),
        entryKey:(window as Window & {navigation?: {currentEntry?: {key:string}}}).navigation?.currentEntry?.key ?? null,
        access_token:'fixture-access-1', refresh_token:'fixture-refresh-1',
        token_type:'bearer', expires_at:Math.floor(Date.now()/1000)+3600,
        user:{id:'fixture-a', email:'first@example.invalid', app_metadata:{provider:'email'}},
      }));
    }, project);
    await copy.reload();
    await expect(label(copy)).toHaveText(first);
    await expect(target(copy)).toContainText(/2,?147 kcal/);
    await copy.getByRole('button',{name:/기록 비교/}).click();
    await expect(copy.locator('.sync-record')).toHaveCount(1);
    if (reason !== 'logout') {
      // Model a frozen tab which missed the removal notification.
      await copy.evaluate(() => {
        window.addEventListener('storage', e => e.stopImmediatePropagation(), true);
        document.addEventListener('visibilitychange', e => e.stopImmediatePropagation(), true);
      });
    }
    const unrelated = reason === 'logout' ? await context.newPage() : null;
    if (unrelated) await login(unrelated, second);
    await page.bringToFront();
    if (reason === 'logout') {
      await page.getByRole('button',{name:'로그아웃'}).click();
    } else {
      // A transient server error must not invalidate the session. Feed polling is
      // normally 15 s, so signal reconnection explicitly in this test.
      status = 500;
      await expect.poll(async () => { await retry(); return failedReads; }).toBeGreaterThan(0);
      await expect(label(page)).toHaveText(first);
      await expect(target(page)).toContainText(/2,?147 kcal/);
      status = Number(reason);
      await expect(async () => {
        await retry();
        await expect(page.locator('input[name=email]')).toBeVisible({timeout:400});
      }).toPass({timeout:5000});
    }
    if (reason === '401') await copy.evaluate(() => window.dispatchEvent(new Event('pageshow')));
    if (reason === '403') await copy.reload();
    await expect(copy.locator('input[name=email]')).toBeVisible();
    await expect(copy.locator('.sync-record')).toHaveCount(0);
    for (const p of [page, copy]) {
      await p.bringToFront();
      await expect(p.locator('input[name=email]')).toBeVisible();
      await expect(target(p)).not.toContainText(/2,?147 kcal/);
      await p.reload();
      await expect(p.locator('input[name=email]')).toBeVisible();
      await expect(target(p)).not.toContainText(/2,?147 kcal/);
    }
    if (unrelated) {
      await unrelated.reload();
      await expect(label(unrelated)).toHaveText(second);
      await expect(target(unrelated)).toContainText(/2,?147 kcal/);
    }
    expect(signIns).toBe(unrelated ? 2 : 1);
  });
}
