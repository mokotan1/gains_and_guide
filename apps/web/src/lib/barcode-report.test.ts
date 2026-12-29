import {afterEach, expect, test, vi} from 'vitest';
import {ProductIssue, remoteProduct} from './food-catalog';

afterEach(()=>vi.unstubAllGlobals());

test('a mismatch is distinct from a choice and mixed barcode responses are rejected', async () => {
  const code = '8800000000008';
  const label = { code, name: '테스트 쌀밥', manufacturer: '가상식품', retired: false, category: '',
    reference: { basis: 100, unit: 'g', year: 2026, match: 'report', kcal: 140, nutrients: { c: 31, p: 3, f: 0.4 } } };
  const run = async (payload: object) => {
    vi.stubGlobal('fetch', vi.fn().mockImplementation(async (url: string) =>
      Response.json(url.includes('/generated/') ? { origin: 'https://sample.supabase.co', key: 'sb_publishable_sample' }
        : { item: null, status: 'ambiguous', ...payload })));
    return remoteProduct(code);
  };
  await expect(run({ reason: 'name_mismatch' })).rejects.toThrow('제품명이 달라요');
  await expect(run({ status: 'incomplete', reason: 'name_mismatch', hint: label })).rejects.toThrow('제품명 표기가 달라요');
  const other = { ...label, name: '테스트 현미밥' };
  await expect(run({ reason: 'multiple', candidates: [label, other] })).rejects.toMatchObject({
    candidates: [{ name: label.name }, { name: other.name }], hint: undefined,
  });
  await expect(run({ reason: 'multiple', candidates: [label, { ...other, code: '123' }] }))
    .rejects.toMatchObject({ candidates: [] });
});

test('a label can only prefill a form for its own barcode and never resolves as food', async () => {
  const code = '8800000000008';
  const reference = { basis: 50, unit: 'ml', year: 2021, match: 'name', kcal: 8, nutrients: { c: 2, p: 0, f: 0 } };
  const hint = { code, name: '제품', manufacturer: '제조사', category: '음료', retired: true, reference };
  const run = async (row: unknown) => {
    vi.stubGlobal('fetch', vi.fn().mockImplementation(async (url: string) =>
      Response.json(url.includes('/generated/') ? { origin: 'https://sample.supabase.co', key: 'sb_publishable_sample' }
        : { item: null, status: 'incomplete', hint: row })));
    return remoteProduct(code);
  };
  await expect(run(hint)).rejects.toMatchObject({ hint: { reference, retired: true } });
  await expect(run({ ...hint, code: '8800287260119' })).rejects.toMatchObject({ hint: undefined });
  await expect(run({ ...hint, manufacturer: ' ' })).rejects.toSatisfy(
    (e: ProductIssue) => e.hint?.name === hint.name && !e.hint.reference
  );
  await expect(run({ ...hint, reference: { ...reference, kcal: null } })).rejects.toSatisfy(
    (e: ProductIssue) => e.hint?.name === hint.name && !e.hint.reference
  );
});

test('web barcode queries send only the number, platform and input method',async()=>{
  const code='8800000000008';
  const fetchMock=vi.fn().mockImplementation(async (url:string)=>url.includes('/generated/')?
    Response.json({origin:'https://sample.supabase.co',key:'sb_publishable_sample'}):
    Response.json({item:null,status:'not_found'}));
  vi.stubGlobal('fetch',fetchMock);
  await expect(remoteProduct('1234')).rejects.toThrow();
  expect(fetchMock).not.toHaveBeenCalled();
  for(const method of ['manual','scan'] as const) {
    expect(await remoteProduct(code,method)).toBeUndefined();
    const [url,options]=fetchMock.mock.calls.at(-1)!;
    expect(Object.fromEntries(new URL(url).searchParams)).toEqual({code,platform:'web',input_method:method});
    expect(options.credentials).toEqual('omit');
  }
});
test('failed and incomplete lookups are never shown as missing',async()=>{
  for(const status of ['ambiguous','incomplete','unexpected']) {
    vi.stubGlobal('fetch',vi.fn().mockResolvedValueOnce(Response.json({origin:'https://sample.supabase.co',key:'sb_publishable_sample'}))
      .mockResolvedValueOnce(Response.json({item:null,status})));
    await expect(remoteProduct('8800000000008')).rejects.toThrow(status==='unexpected'?Error:ProductIssue);
  }
});
