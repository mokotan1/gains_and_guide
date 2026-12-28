import { expect, test, type Page } from '@playwright/test';

const code = '8801001236731';
const hintCode = '8800287260119';
const sharedCode = '8800247710012';
const button = (page: Page, name: string) => page.getByRole('button', { name, exact: true });
const dialog = (page: Page) => page.getByRole('dialog');
const input = (page: Page) => page.getByPlaceholder('8자리 또는 12~14자리');

async function fixture(page: Page) {
  const requests: Record<string, string>[] = [];
  const errors: string[] = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.route('**/*', async (route) => {
    const url = new URL(route.request().url());
    if (url.pathname === '/generated/food-api.json')
      return route.fulfill({ json: { origin: 'https://sample.supabase.co', key: 'sb_publishable_stub' } });
    if (url.hostname === '127.0.0.1') return route.continue();
    if (url.hostname !== 'sample.supabase.co' || url.pathname !== '/functions/v1/products')
      return route.abort();
    const params = Object.fromEntries(url.searchParams);
    requests.push(params);
    if (params.code === sharedCode)
      return route.fulfill({ json: { status: 'ambiguous', reason: 'multiple', item: null,
        candidates: ['가상 흰밥', '가상 잡곡밥'].map((name, i) => ({
          code: sharedCode, name, manufacturer: '가상 제조사 ' + (i + 1), category: '즉석밥', retired: false,
          reference: { basis: 100, unit: 'g', year: 2025, match: 'report', kcal: 140 + i * 10,
            nutrients: { c: 30 + i * 2.5, p: 3, f: 0.9 } },
        })) } });
    if (params.code === hintCode)
      return route.fulfill({ json: { status: 'incomplete', item: null, hint: {
        code: hintCode, name: '테스트 김', manufacturer: '가상식품', category: '조미김', retired: false,
        reference: { basis: 100, unit: 'g', year: 2025, match: 'report', kcal: 600,
          nutrients: { c: 40, p: 20, f: 46.67 } },
      } } });
    if (params.code !== code || requests.filter(x => x.code === code).length > 1)
      return route.fulfill({ json: { status: 'not_found', item: null } });
    return route.fulfill({ json: { status: 'found', item: {
      name: '가상 닭가슴살', source: 'mfds', manufacturer: '가상식품', code, unit: 'g',
      basis: 100, kcal: 110, nutrients: { c: 1, p: 22, f: 2 },
    } } });
  });
  await page.goto('/#nutrition');
  await button(page, '식사 추가').click();
  return { requests, errors };
}

test('번호 붙여넣기, 영양표, 저장, 이름 검색, 즐겨찾기 및 기기 제품 재사용', async ({ page }, info) => {
  const { requests, errors } = await fixture(page);
  await button(page, '바코드').click();
  for (const invalid of ['0' + code + '9', 'x' + code, '8801001236732']) {
    await input(page).fill(invalid);
    await button(page, '바코드로 찾기').click();
    await expect(dialog(page)).toContainText('검증 숫자');
  }
  expect(requests).toHaveLength(0);
  await input(page).fill('880 100-1236731');
  await button(page, '바코드로 찾기').click();
  await page.getByLabel('먹은 양', { exact: true }).fill('115');
  await expect(dialog(page)).toContainText('섭취 열량 127 kcal');
  expect(requests).toEqual([{ code, platform: 'web', input_method: 'manual' }]);
  await button(page, '식사 저장').click();
  await expect(dialog(page)).toHaveCount(0);
  await page.reload();
  await expect(page.getByText('가상 닭가슴살', { exact: true })).toBeVisible();
  await button(page, '식사 추가').click();
  await page.getByPlaceholder('식품 이름 검색').fill('가상닭가슴살');
  await expect(dialog(page)).toContainText('내가 기록한 식품');
  await button(page, '가상 닭가슴살 즐겨찾기').click();
  await button(page, '즐겨찾기').click();
  const search = page.getByPlaceholder('즐겨찾기 검색');
  await search.fill('없는상품');
  await expect(dialog(page)).toContainText('일치하는 즐겨찾기가 없어요');
  await search.fill('가상 식품');
  await expect(dialog(page)).toContainText('가상 닭가슴살');
  await search.fill('0' + code);
  await expect(dialog(page)).toContainText('가상 닭가슴살');
  await search.fill('880-100-1236731');
  await expect(dialog(page)).toContainText('가상 닭가슴살');
  await button(page, '바코드').click();
  await input(page).fill('0' + code);
  await button(page, '바코드로 찾기').click();
  await expect(button(page, '저장한 제품 사용')).toBeVisible();
  expect(requests).toHaveLength(1);
  await button(page, '온라인으로 다시 조회').click();
  await expect(dialog(page)).toContainText('기기에 저장한 제품은 그대로');
  await page.screenshot({ path: info.outputPath('saved.png') });
  await button(page, '저장한 제품 사용').click();
  await expect(dialog(page)).toContainText('가상 닭가슴살');
  expect(errors).toEqual([]);
});

test('바코드 사진은 기기에서만 인식하고 확인한 뒤 스캔 요청을 한 번 보낸다', async ({ page }, info) => {
  const { requests, errors } = await fixture(page);
  await button(page, '바코드').click();
  const png = await page.evaluate(() => {
    // Independent EAN-13 fixture for 8801001236731.
    const modules = '10101101110100111001100101001110100111001100101010110110010000101010000100010010000101100110101';
    const canvas = document.createElement('canvas');
    canvas.width = 702;
    canvas.height = 300;
    const context = canvas.getContext('2d')!;
    context.fillStyle = 'white';
    context.fillRect(0, 0, 702, 300);
    context.fillStyle = 'black';
    [...modules].forEach((value, i) => {
      if (value === '1') context.fillRect((11 + i) * 6, 18, 6, 260);
    });
    return canvas.toDataURL().split(',')[1];
  });
  const file = page.locator('input[type=file]');
  await input(page).fill(hintCode);
  await file.setInputFiles({ name: 'bad.png', mimeType: 'image/png', buffer: Buffer.from('bad') });
  await expect(dialog(page)).toContainText('사진을 읽지 못했어요');
  await expect(input(page)).toHaveValue('');
  await file.setInputFiles({ name: 'test.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') });
  await expect(input(page)).toHaveValue(code);
  expect(requests).toEqual([]);
  await page.screenshot({ path: info.outputPath('photo.png') });
  await button(page, '바코드로 찾기').click();
  await expect(dialog(page)).toContainText('가상 닭가슴살');
  expect(requests).toEqual([{ code, platform: 'web', input_method: 'scan' }]);
  expect(errors).toEqual([]);
});

test('참고 제품은 취소 시 저장하지 않고 기준량과 실제 섭취량을 구분한다', async ({ page }, info) => {
  const { requests, errors } = await fixture(page);
  for (const attempt of [1, 2]) {
    await button(page, '바코드').click();
    await input(page).fill(hintCode);
    await button(page, '바코드로 찾기').click();
    await expect(dialog(page)).toContainText('품목보고번호 일치');
    await expect(button(page, '식사 저장')).toHaveCount(0);
    await page.getByRole('button', { name: /영양표와 일치해요/ }).click();
    await page.getByLabel('먹은 양', { exact: true }).fill('15');
    await expect(dialog(page)).toContainText('섭취 열량 90 kcal');
    if (attempt === 1) {
      await button(page, '닫기').click();
      await page.reload();
      await button(page, '식사 추가').click();
    }
  }
  expect(requests).toHaveLength(2);
  await button(page, '식사 저장').click();
  await expect(dialog(page)).toHaveCount(0);
  await page.reload();
  await expect(page.getByText('테스트 김', { exact: true })).toBeVisible();
  await expect(page.getByText('탄수화물 6 g · 단백질 3 g · 지방 7 g')).toBeVisible();
  await page.screenshot({ path: info.outputPath('nutrition.png'), fullPage: true });
  expect(errors).toEqual([]);
});

test('동일 번호의 두 제품 중 포장 확인 후 다시 고른 제품만 저장한다', async ({ page }) => {
  const { requests, errors } = await fixture(page);
  await button(page, '바코드').click();
  await input(page).fill(sharedCode);
  await button(page, '바코드로 찾기').click();
  await expect(dialog(page)).toContainText('포장과 일치하는 제품과 제조사');
  await expect(button(page, '식사 저장')).toHaveCount(0);
  await page.getByRole('button', { name: /가상 흰밥/ }).click();
  await button(page, '다른 후보 보기').click();
  await page.getByRole('button', { name: /가상 잡곡밥/ }).click();
  await page.getByRole('button', { name: /영양표와 일치해요/ }).click();
  await page.getByLabel('먹은 양', { exact: true }).fill('210');
  await expect(dialog(page)).toContainText('섭취 열량 315 kcal');
  await button(page, '식사 저장').click();
  await expect(dialog(page)).toHaveCount(0);
  await page.reload();
  await expect(page.getByText('가상 잡곡밥', { exact: true })).toBeVisible();
  await expect(page.getByText('가상 흰밥')).toHaveCount(0);
  expect(requests).toHaveLength(1);
  expect(errors).toEqual([]);
});

test('외부 검색 장애 시 기본 목록에서 띄어쓰기가 다른 음식도 g 기준으로 저장한다', async ({ page }) => {
  const { errors } = await fixture(page);
  await page.getByPlaceholder('식품 이름 검색').fill('현미 밥');
  await dialog(page).getByText('현미밥', { exact: true }).first().click();
  await expect(dialog(page)).toContainText('100g당 172 kcal');
  await page.getByLabel('먹은 양', { exact: true }).fill('210');
  await expect(dialog(page)).toContainText('섭취 열량 361 kcal');
  await button(page, '식사 저장').click();
  await expect(dialog(page)).toHaveCount(0);
  await page.reload();
  await expect(page.getByText('현미밥', { exact: true })).toBeVisible();
  await expect(page.getByText('361 kcal', { exact: true }).first()).toBeVisible();
  expect(errors).toEqual([]);
});

test('탄단지 열량을 확인하고 직접 입력한 열량을 선택적으로 바꾼다', async ({ page }) => {
  await fixture(page);
  await button(page, '탄단지').click();
  for (const label of ['탄수화물', '단백질', '지방'])
    await page.getByLabel(label, { exact: true }).fill('10');
  await expect(dialog(page)).toContainText('탄단지 환산 열량 170 kcal');
  await button(page, '입력한 성분으로 직접 기록').click();
  await page.getByLabel('지방', { exact: true }).fill('0');
  const calories = page.getByLabel('기준량당 열량', { exact: true });
  await expect(calories).toHaveValue('170');
  await button(page, '탄단지 환산 열량 80 kcal 적용').click();
  await expect(calories).toHaveValue('80');
  await expect(dialog(page)).toContainText('섭취 열량 80 kcal');
  await button(page, '식사 저장').click();
  await expect(dialog(page)).toBeVisible();
  await page.getByPlaceholder('음식이나 제품 이름').fill('가상 간식');
  await button(page, '식사 저장').click();
  await expect(dialog(page)).toHaveCount(0);
});

test('같은 바코드를 온라인에서 다시 찾을 때 이전 1회를 1g으로 바꾸지 않는다', async ({ page }) => {
  const { requests } = await fixture(page);
  await button(page, '바코드').click();
  await input(page).fill(code);
  await button(page, '이 번호에 영양표 직접 등록').click();
  await page.getByPlaceholder('음식이나 제품 이름').fill('한 팩');
  await page.getByLabel('기준량당 열량', { exact: true }).fill('300');
  await button(page, '식사 저장').click();
  await button(page, '한 팩 수정').click();
  await button(page, '식품 다시 선택').click();
  await button(page, '바코드').click();
  await input(page).fill(code);
  await button(page, '바코드로 찾기').click();
  await button(page, '온라인으로 다시 조회').click();
  await expect(page.getByLabel('먹은 양', { exact: true })).toHaveValue('100');
  await expect(dialog(page)).toContainText('섭취 열량 110 kcal');
  expect(requests).toHaveLength(1);
});
