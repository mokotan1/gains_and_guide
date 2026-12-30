import { randomUUID } from 'node:crypto';
import { expect, test } from '@playwright/test';

test('임시 메일 인증과 복구 후 새 비밀번호로 로그인', async ({context,page,request},info) => {
  test.skip(process.env.TEST_LOCAL_MAIL !== '1', 'Requires mail-test.yaml');
  test.setTimeout(50000);
  const api = 'http://127.0.0.1:55322';
  const inbox = 'http://127.0.0.1:55323/api/v1/';
  const email = randomUUID() + '@example.test';
  const password = randomUUID(), replacement = randomUUID();
  const outside: string[] = [];
  await context.route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin === 'http://127.0.0.1:55321') {
      url.port = '55322';
      return route.continue({url:url.href});
    }
    if ([api,'http://127.0.0.1:3217'].includes(url.origin)) return route.continue();
    outside.push(url.hostname);
    return route.abort();
  });
  async function follow(type: string) {
    let link: URL | undefined;
    await expect.poll(async () => {
      const box = await (await request.get(inbox+'search?query='+encodeURIComponent('to:'+email))).json();
      for(const item of box.messages) {
        const message = await (await request.get(inbox+'message/'+item.ID)).json();
        const url = new URL(message.HTML.match(/href="([^"]+)"/)[1].replaceAll('&amp;','&'));
        if (url.searchParams.get('type') === type && url.origin === api && url.pathname === '/auth/v1/verify') {
          link = url;
          return true;
        }
      }
      return false;
    }).toBe(true);
    const fresh = await context.newPage();
    await fresh.goto(link!.href);
    return fresh;
  }
  const button = (name:string) => page.getByRole('button',{name,exact:true});
  // Provision an unconfirmed test user only on the disposable mail service.
  const fixture = await request.post(api + '/auth/v1/signup', {
    params: {redirect_to:'http://127.0.0.1:3217/?records_confirm=1'},
    headers: {apikey:'local-records-only'}, data: {email,password}, maxRedirects:0,
  });
  expect(fixture.ok()).toBe(true);
  const confirmed = await follow('signup');
  await expect(confirmed.getByText(/인증 링크를 열었어요/)).toBeVisible();
  await confirmed.close();
  await page.goto('/#profile');
  await button('비밀번호 설정·재설정').click();
  await page.locator('input[name=email]').fill(email);
  await button('비밀번호 설정 메일 받기').click();
  await expect(page.getByText(/최신 링크/)).toBeVisible();
  const reset = await follow('recovery');
  await expect(reset.locator('input[name=repeat]')).toBeVisible();
  expect(new URL(reset.url()).searchParams.has('code')).toBe(false);
  await reset.locator('section').screenshot({path:info.outputPath('reset.png')});
  await reset.locator('input[name=password]').fill(replacement);
  await reset.locator('input[name=repeat]').fill(password);
  const change = reset.getByRole('button',{name:'비밀번호 변경'});
  await change.click();
  await expect(reset.getByText('비밀번호가 서로 달라요.')).toBeVisible();
  await reset.locator('input[name=repeat]').fill(replacement);
  await change.click();
  await expect(reset.getByText(/변경했어요/)).toBeVisible();
  await reset.close();
  await page.goto('/#profile');
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill(replacement);
  await button('로그인').click();
  await expect(button('로그아웃')).toBeVisible();
  await button('로그아웃').click();
  await expect(button('로그인')).toBeVisible();
  await page.goto('/?records_recovery=1&code=invalid');
  await expect(page.getByText(/링크가 만료/)).toBeVisible();
  expect(outside).toEqual([]);
});
