import { expect, test } from '@playwright/test';
import { randomUUID } from 'node:crypto';
import { createClient } from '@supabase/supabase-js';

test('웹 화면을 열어둔 상태에서 운동과 식사가 들어오고 로그아웃 시 원래 기록만 유지된다', async ({page}, info) => {
  test.skip(process.env.TEST_LOCAL_RECORDS !== '1', 'Local disposable server only');
  test.setTimeout(65000);
  const url = process.env.TEST_WORKER === '1' ? 'http://127.0.0.1:55331' : 'http://127.0.0.1:55321';
  await page.route('**/*', route => new URL(route.request().url()).hostname === '127.0.0.1'
    ? route.continue() : route.abort());
  const app = createClient(url, 'local-records-only', {auth:{persistSession:false,autoRefreshToken:false}});
  const email = randomUUID() + '@example.com', password = randomUUID();
  const signup = await app.auth.signUp({email,password});
  expect(signup.error).toBeNull();
  const button = (name:string) => page.getByRole('button',{name,exact:true});
  await page.goto('/');
  await page.getByLabel('백 스쿼트 1세트 중량').fill('35');
  await page.getByLabel('백 스쿼트 1세트 횟수').fill('5');
  await page.getByLabel('1세트 완료').click();
  await button('운동 저장').click();
  await expect(page.getByText('35kg × 5회')).toBeVisible();
  await button('프로필').click();
  await expect(page.getByText(/로컬 테스트용/)).toBeVisible();
  await page.locator('input[name=email]').fill(email);
  await page.locator('input[name=password]').fill(password);
  await button('로그인').click();
  await expect(page.getByText('계정 기록 연결됨')).toBeVisible();
  await button('운동 내역').click();
  const date = await page.evaluate(() => new Date().toLocaleDateString('sv-SE'));
  const put = async (kind:string, data:object) => {
    const result = await app.rpc('save_record_v1',{p_input:{
      request_id:randomUUID(),expected_version:0,id:randomUUID(),kind,date,data,
    }});
    expect(result.error).toBeNull();
  };
  await put('workout',{started_at:new Date().toISOString(),sets:[
    {id:'first',exercise_id:'squat',name:'앱 스쿼트',kg:73,reps:6}
  ]});
  await put('food',{meal:'lunch',quantity:123,food:{name:'앱 테스트 식사',id:'sample',
    source:'예시',unit:'g',basis:100,kcal:100,nutrients:{}}});
  await expect(page.getByText('73kg × 6회')).toBeVisible({timeout:27000});
  await expect(page.getByText('35kg × 5회')).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.screenshot({path:info.outputPath('auto-workout.png'),fullPage:true});
  await button('식단').click();
  await expect(page.getByText('앱 테스트 식사',{exact:true})).toHaveCount(1);
  await page.screenshot({path:info.outputPath('auto-food.png'),fullPage:true});
  await button('프로필').click();
  await button('로그아웃').click();
  await button('운동 내역').click();
  await expect(page.getByText('73kg × 6회')).toHaveCount(0);
  await expect(page.getByText('35kg × 5회')).toBeVisible();
  await button('식단').click();
  await expect(page.getByText('앱 테스트 식사')).toHaveCount(0);
});
