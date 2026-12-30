import { expect, test } from '@playwright/test';

const site = process.env.GG_MOCK_ORIGIN ?? 'http://127.0.0.1:3217';
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(site)) throw Error('Use a local server');
test.skip(process.env.TEST_MOCK_SOCIAL !== '1' || process.env.TEST_MOCK_WORKER === '1',
  'Local mocked personal build only');
test.use({ serviceWorkers: 'block' });

for (const compare of [false, true]) {
  test('개인정보 안내 전체 폭과 접기 · 기록 비교 ' + (compare ? '있음' : '없음'), async ({page}, info) => {
    const uid = '12345678-1111-4111-8111-111111111111';
    const user = { id: uid, email: 'layout@example.invalid', app_metadata: { provider: 'email' } };
    const records = compare ? [{ kind:'goal', id:'goal', version:1, date:'1970-01-01',
      data:{mode:'fixed',factor:1.3,fixed:2040,deficit:300} }] : [];
    await page.context().route('**/*', route => {
      const u = new URL(route.request().url());
      if (u.origin === site) return route.continue();
      if (u.origin !== 'https://ckueipwreznrmwiuuegk.supabase.co') return route.abort();
      if (u.pathname === '/auth/v1/settings') return route.fulfill({ json:{external:{email:true}} });
      if (u.pathname === '/auth/v1/token') return route.fulfill({json:{
        user, access_token:'mock-layout', refresh_token:'mock-refresh', token_type:'bearer', expires_in:3600,
      }});
      if (u.pathname === '/rest/v1/rpc/export_account_records_v1' || u.pathname === '/rest/v1/rpc/read_records_v1')
        return route.fulfill({json:{account_id:uid, records, bodies:[], legacy:[], metrics:[], timings:[]}});
      return route.abort();
    });
    await page.goto(site+'/#profile');
    await page.locator('input[name=email]').fill(user.email);
    await page.locator('input[name=password]').fill('mock-password');
    await page.getByRole('button',{name:'로그인',exact:true}).click();
    const footer = page.locator('.sync-footer');
    const summary = footer.locator('summary');
    await expect(summary).toBeVisible();
    await expect(footer.getByRole('button')).toHaveCount(compare ? 1 : 0);
    await summary.click();
    const link = footer.getByRole('link',{name:'개인정보 처리방침'});
    await expect(link).toBeVisible();
    await page.evaluate(() => document.fonts.ready);
    const layout = await footer.evaluate(el => {
      const rect = (s:string) => el.querySelector(s)!.getBoundingClientRect();
      const box = el.getBoundingClientRect();
      return { height:rect('summary').height, ratio:rect('p').width / box.width,
        aligned:Math.abs(rect('p').left-rect('a').left)<2, overflow:el.scrollWidth-el.clientWidth,
        overlap:!!el.querySelector('button') && rect('button').right > rect('summary').left &&
          rect('button').bottom > rect('summary').top };
    });
    expect(layout.height).toBeLessThanOrEqual(44);
    expect(layout.ratio).toBeGreaterThan(.96);
    expect(layout.aligned).toBeTruthy();
    expect(layout.overflow).toBeLessThanOrEqual(1);
    expect(layout.overlap).toBeFalsy();
    await footer.screenshot({path:info.outputPath('privacy-open.png')});
    await summary.click();
    await expect(link).toBeHidden();
  });
}
