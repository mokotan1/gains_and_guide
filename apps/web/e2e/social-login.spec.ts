import { createHash } from 'node:crypto';
import { expect, test, type Page, type Route } from '@playwright/test';

// Run only with a personal build served locally. Never forward a non-loopback
// request, even if an SDK changes endpoint or a fixture is incomplete.
const site = 'http://127.0.0.1:3217';
const project = 'https://ckueipwreznrmwiuuegk.supabase.co';
const redirect = site + '/?records_login=1';
const providers = [
  ['google', 'Google 계정으로 로그인', 'https://accounts.google.com/o/oauth2/v2/auth', 'demo@example.invalid'],
  ['kakao', '카카오 로그인', 'https://kauth.kakao.com/oauth/authorize', '카카오 계정 · 12345678'],
  ['custom:naver', '네이버 로그인', 'https://nid.naver.com/oauth2/authorize', '네이버 계정 · 12345678'],
] as const;

test.skip(process.env.TEST_MOCK_SOCIAL !== '1', 'Only for local mocked personal builds');
test.use({ serviceWorkers: 'block' });

for (const [id, button, providerUrl, label] of providers) {
  test(button + ' · PKCE 복귀, 표시, 로그아웃', async ({ page }, info) => {
    let challenge = '', exchanges = 0, reads = 0;
    const outside: string[] = [];
    await page.context().route('**/*', async route => {
      const req = route.request();
      const u = new URL(req.url());
      if (u.origin === site) return route.continue();
      if (u.origin + u.pathname === providerUrl) {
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
          expect(q.get('redirect_to')).toBe(redirect);
          expect(q.get('code_challenge_method')).toBe('s256');
          expect(q.getAll('scope')).toEqual(id === 'kakao' ? [''] : []);
          expect(q.get('scopes')).toBe(id === 'custom:naver' ? 'openid' : null);
          if (req.isNavigationRequest()) expect(q.get('code_challenge')).toBe(challenge);
          else challenge = q.get('code_challenge')!;
          const target = new URL(providerUrl);
          target.search = new URLSearchParams({
            response_type:'code', client_id:'fixture', state:'fixture',
            redirect_uri:project+'/auth/v1/callback',
            ...(id === 'kakao' && { scope: '' }),
          }).toString();
          if (id === 'google') return route.fulfill({json: {url:target.href}});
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
              email:id === 'google' ? label : '',app_metadata:{provider:id},user_metadata:{}},
          }});
        }
        if (u.pathname === '/rest/v1/rpc/read_records_v1') {
          reads++;
          const date = req.postDataJSON().p_input.date;
          return route.fulfill({json:{records:[
            {kind:'workout', id:'fixture-'+date, date, version:1,
              data:{started_at:date+'T01:00:00Z',sets:[
                {id:'set',exercise_id:'squat',name:'앱 스쿼트',kg:73,reps:6}
              ]}},
            {kind:'food', id:'meal-'+date, date, version:1,
              data:{meal:'lunch',quantity:123,food:{name:'앱 테스트 식사',id:'sample',
                source:'예시',unit:'g',basis:100,kcal:100,nutrients:{}}}},
            {kind:'goal',id:'goal',date:'1970-01-01',version:1,
              data:{mode:'fixed',factor:1.2,deficit:0,fixed:2200}},
          ]}});
        }
        if (u.pathname === '/auth/v1/logout') return route.fulfill({status:204});
      }
      outside.push(u.host + u.pathname);
      return route.abort();
    });
    await page.goto('/');
    await page.getByRole('button',{name:'프로필',exact:true}).click();
    await expect(page.locator('.social-logins button')).toHaveCount(3);
    const buttonNamed = (name: string) => page.getByRole('button',{name,exact:true});
    const body = page.getByRole('heading',{name:'내 신체 정보'});
    const goals = page.getByRole('heading',{name:'에너지와 섭취 목표'});
    const account = page.getByRole('heading',{name:'웹과 앱 연결'});
    for (const card of [body, goals, account]) await expect(card).toBeVisible();
    const left = (await body.boundingBox())!;
    const right = (await account.boundingBox())!;
    const lower = (await goals.boundingBox())!;
    expect(lower.y).toBeGreaterThan(left.y);
    if (info.project.name === 'desktop') expect(right.x).toBeGreaterThan(left.x + left.width);
    else expect(right.y).toBeGreaterThan(lower.y);
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
    if (id === 'google') await page.screenshot({path:info.outputPath('social.png'), fullPage:true});
    if (id === 'kakao') {
      await buttonNamed('기초대사량 계산기').click();
      await page.getByLabel('계산 방식').selectOption('weightOnly');
      await page.getByLabel('체중',{exact:true}).fill('71');
      await page.getByLabel('목표 방식').selectOption('fixed');
      await page.getByLabel('고정 목표',{exact:true}).fill('2150');
      await buttonNamed('체성분·목표 저장').click();
      await expect(page.locator('.body-values')).toContainText('71 kg');
    }
    await page.getByRole('button',{name:button,exact:true}).click();
    await expect(page.locator('.account-user b')).toHaveText(label);
    await expect(page).toHaveURL(site+'/#profile');
    await expect.poll(() => reads).toBeGreaterThan(0);
    expect(exchanges).toBe(1);
    const firstReads = reads;
    await page.reload();
    await expect(page.locator('.account-user b')).toHaveText(label);
    await expect.poll(() => reads).toBeGreaterThan(firstReads);
    expect(exchanges).toBe(1);
    const targets = page.locator('.profile-targets');
    await expect(targets).toContainText(id === 'kakao' ? /2,?150 kcal/ : /2,?200 kcal/);
    if (id === 'kakao') await expect(page.locator('.body-values')).toContainText('71 kg');
    await buttonNamed('식단 보기').click();
    await expect(page.getByText('앱 테스트 식사',{exact:true})).toBeVisible();
    await buttonNamed('운동 내역').click();
    await expect(page.getByText('73kg × 6회').first()).toBeVisible();
    await buttonNamed('프로필').click();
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
    if (id === 'kakao') {
      await expect(page.locator('.body-values')).toContainText('71 kg');
      await expect(targets).toContainText(/2,?150 kcal/);
    } else await expect(targets).not.toContainText(/2,?200 kcal/);
    await buttonNamed('운동 내역').click();
    await expect(page.getByText('73kg × 6회')).toHaveCount(0);
    await buttonNamed('식단').click();
    await expect(page.getByText('앱 테스트 식사',{exact:true})).toHaveCount(0);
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
    ['&error=server_error&error_description=private-test','이용 권한'],
    ['&error=invalid_request&error_code=bad_oauth_state','다시 시작'],
    ['#error=invalid_request&error_code=bad_oauth_state','다시 시작'],
    ['&code=replayed','만료'],
  ]) {
    if (!suffix.includes('replayed')) await page.evaluate(() => {
      sessionStorage.setItem('gg-records-login-v1',JSON.stringify({
        provider:'kakao',created:Date.now(),verifier:'fixture',
      }));
    });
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
  expect(await page.evaluate(() => sessionStorage.getItem('gg-records-login-v1'))).toBeNull();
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
      page.once('dialog', dialog => dialog.accept());
      await page.locator('.exchange-item').getByText('계정에 보내기').click();
      await expect(page.locator('input[name=email]')).toBeVisible();
      await expect(target(page)).not.toContainText(/2,?147 kcal/);
      await page.reload();
      await expect(page.locator('input[name=email]')).toBeVisible();
      await page.getByRole('button', {name:'운동 내역', exact:true}).click();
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
    await expect(copy.locator('.exchange-item')).toHaveCount(1);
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
    await expect(copy.locator('.exchange-item')).toHaveCount(0);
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
