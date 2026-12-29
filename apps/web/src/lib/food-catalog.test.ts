import { afterEach, expect, test, vi } from 'vitest';
import { remoteProduct, ProductIssue } from './food-catalog';

afterEach(()=>{vi.unstubAllGlobals();});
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
