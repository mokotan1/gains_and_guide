import { gzipSync } from 'node:zlib';
import { expect, test, vi } from 'vitest';
import { searchFood } from './food-catalog';

test('기본 목록은 앱과 같이 동명 일반식품 중 g 기준을 먼저 보여주고 단위는 유지한다', async () => {
  const rice = {
    name: '현미밥', search_name: '현미밥', basis: 100, nutrients: {}, groups: 1, stores: 0,
  };
  const seed = [
    { ...rice, code: 'a', unit: 'ml', kcal: 121 },
    { ...rice, code: 'b', unit: 'g', kcal: 172 },
    { ...rice, code: 'c', unit: 'g', kcal: 150, groups: 4, stores: 2 },
  ];
  const data = gzipSync(JSON.stringify(seed));
  const fetch = vi.fn(async () => new Response(new Uint8Array(data)));
  vi.stubGlobal('fetch', fetch);
  try {
    const signal = new AbortController().signal;
    const result = await searchFood('현미 밥', 0, 0, 0, signal, true);
    expect(result.items.map(f => [f.unit, f.kcal])).toEqual([['g', 172], ['ml', 121], ['g', 150]]);
    expect((await searchFood('', 4, 2, 0, signal, true)).items[0].id).toBe('mfds:c');
    expect(fetch).toHaveBeenCalledTimes(1);
    expect(fetch).toHaveBeenCalledWith('/generated/foods.gz');
  } finally {
    vi.unstubAllGlobals();
  }
});
