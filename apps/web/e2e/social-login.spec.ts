import { createHash } from 'node:crypto';
import { expect, test } from '@playwright/test';

// Run only with a personal build served locally. Never forward a non-loopback
// request, even if an SDK changes endpoint or a fixture is incomplete.
const site = 'http://127.0.0.1:3217';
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
          expect(q.get('scope')).toBe(id === 'kakao' ? 'profile_nickname,profile_image' : null);
          expect(q.get('scopes')).toBe(id === 'custom:naver' ? 'openid' : null);
          if (req.isNavigationRequest()) expect(q.get('code_challenge')).toBe(challenge);
          else challenge = q.get('code_challenge')!;
          const target = new URL(providerUrl);
          target.search = new URLSearchParams({
            response_type:'code', client_id:'fixture', state:'fixture',
            redirect_uri:project+'/auth/v1/callback',
            ...(id === 'kakao' && { scope: 'profile_nickname,profile_image' }),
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
    await expect(page).toHaveURL(site+'/#profile');
    await expect.poll(() => reads).toBeGreaterThan(0);
    expect(exchanges).toBe(1);
    const firstReads = reads;
    await page.reload();
    await expect(page.locator('.account-user b')).toHaveText(label);
    await expect.poll(() => reads).toBeGreaterThan(firstReads);
    expect(exchanges).toBe(1);
    // Test only presence of synthetic markers, never return storage contents.
    const retained = await page.evaluate(() => ({
      permanent: /synthetic-|gg-records-login|mock-code/.test(JSON.stringify(localStorage)),
      extra: /synthetic-provider|gg-records-login|mock-code/.test(JSON.stringify(sessionStorage)),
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
    const previous = JSON.parse(sessionStorage.getItem(key)!);
    if (previous.user.email !== 'session@example.invalid') throw Error('Wrong fixture');
    sessionStorage.setItem(key, JSON.stringify({...previous, expires_at:1}));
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
