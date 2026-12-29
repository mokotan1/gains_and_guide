import { afterEach, expect, test, vi } from 'vitest';
import { remoteProduct, ProductIssue } from './food-catalog';

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
  vi.resetModules();
});
test('국내 바코드는 원본 기준량과 출처를 보존하고 명확한 미등록만 빈 결과로 처리한다', async ()=>{
  const code='8801007001647';
  let result:unknown={status:'found',item:{source:'mfds',code,name:'제품',unit:'ml',basis:230,kcal:0,nutrients:{na:4}}};
  vi.stubGlobal('fetch', vi.fn(async (url:string)=>Response.json(url.startsWith('/generated/')?
    {origin:'https://example.supabase.co',key:'sb_publishable_test'}:result)));
  expect(await remoteProduct(code)).toMatchObject({basis:230,unit:'ml',kcal:0,source:expect.stringContaining('C005')});
  for(const status of ['ambiguous','incomplete']){
    result={item:null,status};
    await expect(remoteProduct(code)).rejects.toBeInstanceOf(ProductIssue);
  }
  result={item:null};
  await expect(remoteProduct(code)).rejects.toThrow();
  result={item:null,status:'not_found'};
  expect(await remoteProduct(code)).toBeUndefined();
});

test('Worker의 공개 바코드와 식품 검색에 인증 정보를 보내지 않는다', async () => {
  vi.stubEnv('NEXT_PUBLIC_GG_API_ORIGIN', 'http://127.0.0.1:55331');
  const fetch = vi.fn(async (address: string, options: RequestInit) => {
    const url = new URL(address);
    expect(url.origin).toBe('http://127.0.0.1:55331');
    expect(options.headers).toBeUndefined();
    expect(options.credentials).toBe('omit');
    expect(options.redirect).toBe('error');
    if (url.pathname === '/v1/products') {
      expect(url.searchParams.get('code')).toBe('8801007001647');
      return Response.json({ item: null, status: 'not_found' });
    }
    expect(url.pathname).toBe('/v1/foods/catalog');
    expect(url.searchParams.get('term')).toBe('현미밥');
    return Response.json([]);
  });
  vi.stubGlobal('fetch', fetch);
  const catalog = await import('./food-catalog');
  expect(await catalog.remoteProduct('8801007001647')).toBeUndefined();
  expect(await catalog.searchFood('현미 밥', 0, 0, 1, new AbortController().signal))
    .toMatchObject({ items: [], local: false });
  expect(fetch).toHaveBeenCalledTimes(2);
});

test('미리보기에서 Worker 주소를 받아도 바코드 원격 요청을 차단한다', async () => {
  vi.stubEnv('NEXT_PUBLIC_GG_API_ORIGIN', 'https://api.example.test');
  vi.stubEnv('NEXT_PUBLIC_RECORDS_TARGET', 'preview');
  const fetch = vi.fn();
  vi.stubGlobal('fetch', fetch);
  const catalog = await import('./food-catalog');
  await expect(catalog.remoteProduct('8801007001647')).rejects.toThrow();
  expect(fetch).not.toHaveBeenCalled();
});
