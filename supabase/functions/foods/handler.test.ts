import test from "node:test";
import assert from "node:assert/strict";
import { createFoodHandler, normalizeFood, parseFoods } from "./handler.ts";
import { parsePublishableKeys } from "../_shared/publishable_keys.ts";

test("food and product endpoints only accept configured public keys", () => {
  for (const invalid of [undefined, "", "{", "null", "false", '"sb_publishable_example"', '{"invalid":5}']) {
    assert.deepEqual(parsePublishableKeys(invalid), []);
  }
  const configured = { old: "legacy", active: "sb_publishable_example", rotated: "sb_publishable_second" };
  assert.deepEqual(parsePublishableKeys(JSON.stringify(configured)), [configured.active, configured.rotated]);
});

const row = (extra = {}) => ({ FOOD_CD: "fixture", FOOD_NM_KR: "검증용", SERVING_SIZE: "100g", AMT_NUM1: "120", ...extra });
const payload = (items: unknown[]) => ({ response: { header: { resultCode: "00" }, body: { items, totalCount: items.length } } });
const request = (q = "김밥", key = "public-test-key", path = "/foods/search") => new Request(`https://example.test${path}?q=${encodeURIComponent(q)}`, { headers: { apikey: key } });
const setup = (extra = {}) => createFoodHandler({ apiKey: () => "server-only-key", publishableKeys: () => ["public-test-key"], fetcher: async () => Response.json(payload([row()])), ...extra });
const pagedRequest = (query: string, page: string) => new Request(
  `https://example.test/foods/search?${new URLSearchParams({ q: query, page })}`,
  { headers: { apikey: "public-test-key" } },
);

test("verified nutrient basis and real zero energy are preserved", () => {
  assert.equal(normalizeFood(row({ SERVING_SIZE: "250mL", AMT_NUM1: "0" }))?.basisCalories, 0);
  assert.equal(normalizeFood(row({ SERVING_SIZE: "250mL" }))?.unit, "ml");
  assert.equal(normalizeFood(row())?.basisQuantity, 100);
});
test("nutrient fields match the MFDS live schema, including the vitamin A gap", () => {
  const fields = Object.fromEntries(Array.from({ length: 24 }, (_, i) =>
    [`AMT_NUM${i + 2}`, String(i + 2)]));
  assert.deepEqual(normalizeFood(row(fields))?.nutrients, {
    w: 2, p: 3, f: 4, as: 5, c: 6, su: 7, fi: 8,
    ca: 9, fe: 10, ph: 11, k: 12, na: 13, va: 14,
    re: 16, bc: 17, b1: 18, b2: 19, b3: 20, vc: 21,
    vd: 22, ch: 23, sf: 24, tf: 25,
  });
});
test("search emits source zero and leaves missing or invalid nutrient values absent", async () => {
  const handler = setup({ fetcher: async () => Response.json(payload([row({
    AMT_NUM3: " 1.2 ", AMT_NUM4: " ", AMT_NUM6: "-", AMT_NUM9: true,
    AMT_NUM10: "-1", AMT_NUM12: "NaN", AMT_NUM13: "0", AMT_NUM14: null,
    AMT_NUM15: "99", AMT_NUM19: "0x10", AMT_NUM22: "Infinity", AMT_NUM25: 0,
  })])) });
  const result = await (await handler(request())).json();
  assert.deepEqual(result.items[0].nutrients, { p: 1.2, na: 0, tf: 0 });
  assert.equal(normalizeFood(row())?.nutrients, undefined);
});
test("official category fields fill missing nutrients and keep measured zero", async () => {
  const handler = setup({ fetcher: async () => Response.json(payload([row({
    FOOD_CD: "P123-999999999-0001", DB_GRP_CM: "P",
    FOOD_REF_NM: "양념육", FOOD_CAT3_NM: "양념육",
    SERVING_SIZE: "50g", AMT_NUM9: "0", AMT_NUM3: "1.2",
  })])) });
  const result = await (await handler(request())).json();
  const { nutrients, ...reference } = result.items[0];
  assert.deepEqual(Object.keys(reference).sort(), [
    "basisCalories", "basisQuantity", "id", "manufacturer", "name",
    "servingDescription", "servingQuantity", "servingSource",
    "source", "sourceDate", "unit",
  ]);
  const { _e, _r, _rs, ...measured } = nutrients;
  assert.deepEqual(measured, { ca: 0, p: 1.2 });
  assert.equal(_e.ca, undefined);
  assert.equal(_e.fe[4], "대표식품:양념육");
  assert.equal(_e.fe[5], "m");
  assert.equal(_rs, "대표식품:양념육");
  assert.ok(_r.kcal[0] <= 1 && _r.kcal[1] >= 1);
  const full = normalizeFood(row({ DB_GRP_CM: "P", FOOD_REF_NM: "양념육" }))!;
  assert.equal(_e.fe[0] * 2, full.nutrients?._e?.fe[0]);
});
test("small category and longest representative keyword provide low confidence", () => {
  const small = normalizeFood(row({
    DB_GRP_NM: "가공식품", FOOD_CAT3_NM: "빵류",
  }))?.nutrients;
  assert.equal(small?._e?.ca[4], "소분류:빵류");
  assert.equal(small?._e?.ca[5], "l");
  const inferred = normalizeFood(row({
    FOOD_CD: "P123-999999999-0001", FOOD_REF_NM: "해당없음", FOOD_NM_KR: "두부와 간편 양념 육",
  }))?.nutrients;
  assert.equal(inferred?._e?.fe[4], "대표식품:양념육");
  assert.equal(inferred?._e?.fe[5], "l");
  const missingSmallCategory = normalizeFood(row({
    DB_GRP_CM: "P", FOOD_REF_NM: "표본 없는 분류", FOOD_NM_KR: "간편 양념육",
  }))?.nutrients;
  assert.equal(missingSmallCategory?._e?.fe[4], "대표식품:양념육");
  assert.equal(missingSmallCategory?._e?.fe[5], "l");
});
test("an explicit representative falls back to pooled unit bands at low confidence", () => {
  const solid = normalizeFood(row({ DB_GRP_CM: "P", FOOD_REF_NM: "두부" }))?.nutrients;
  const liquid = normalizeFood(row({
    DB_GRP_CM: "P", FOOD_REF_NM: "두부", SERVING_SIZE: "100ml",
  }))?.nutrients;
  assert.equal(solid?._e?.fe?.[5], "m");
  assert.deepEqual(liquid?._e?.fe, [...solid!._e!.fe!.slice(0, 5), "l"]);
});
test("missing energy and ambiguous units never become invented calories", () => {
  for (const AMT_NUM1 of ["", "-", null, true, "NaN", "Infinity", "-1"]) assert.equal(normalizeFood(row({ AMT_NUM1 })), null);
  for (const SERVING_SIZE of ["100", "0g", "100g/100ml", "1인분(200g)", "100kg"]) assert.equal(normalizeFood(row({ SERVING_SIZE })), null);
});
test("an explicit official portion is separate from the nutrient denominator", () => {
  const food = normalizeFood(row({ DISH_ONE_SERVING: "1공기(210g)", NUTRI_AMOUNT_SERVING: "200g", Z10500: "1000g" }))!;
  assert.equal(food.basisQuantity, 100);
  assert.equal(food.basisCalories, 120);
  assert.equal(food.servingQuantity, 210);
  assert.equal(food.servingDescription, "1공기(210g)");
  assert.equal(food.servingSource, "DISH_ONE_SERVING");
  assert.equal(food.basisCalories * food.servingQuantity! / food.basisQuantity, 252);
  const drink = normalizeFood(row({ SERVING_SIZE: "100ml", NUTRI_AMOUNT_SERVING: "200㎖" }))!;
  assert.equal(drink.servingQuantity, 200);
  assert.equal(drink.servingSource, "NUTRI_AMOUNT_SERVING");
});
test("missing, unitless, ranged, incompatible and package amounts cannot pretend to be portions", () => {
  for (const amount of [undefined, null, "", "-", "210", 210, "1인분", "200~300g", "200ml", "0g", "-1g", "Infinityg", "1000g/4회"]) {
    const food = normalizeFood(row({ DISH_ONE_SERVING: amount, NUTRI_AMOUNT_SERVING: amount, Z10500: "1000g" }))!;
    assert.equal(food.servingQuantity, null);
    assert.equal(food.servingSource, null);
    assert.equal(food.basisQuantity, 100);
  }
  // An unusable dish value can fall back to the independent, explicit serving reference.
  assert.equal(normalizeFood(row({ DISH_ONE_SERVING: "1식", NUTRI_AMOUNT_SERVING: "230g" }))?.servingQuantity, 230);
});
test("direct arrays, nested single item and duplicates share the contract", () => {
  assert.equal(parseFoods(payload([row(), row()])).length, 1);
  assert.equal(parseFoods({ header: { resultCode: "00" }, body: { items: { item: row() } } }).length, 1);
  assert.deepEqual(parseFoods({ header: { resultCode: "00" }, body: { items: "", totalCount: 0 } }), []);
  assert.throws(() => parseFoods({ header: { resultCode: "30" } }));
  assert.throws(() => parseFoods({ header: { resultCode: "00" }, body: {} }));
});
test("publishable key is checked before the upstream is called", async () => {
  let calls = 0; const handler = setup({ fetcher: async () => { calls++; return Response.json(payload([])); } });
  assert.equal((await handler(request("밥", "wrong"))).status, 401);
  assert.equal((await handler(new Request("https://example.test/foods/search?q=밥"))).status, 401);
  assert.equal(calls, 0);
});
test("preflight works without credentials and missing configuration is explicit", async () => {
  assert.equal((await setup()(new Request("https://example.test/foods/search", { method: "OPTIONS" }))).status, 204);
  assert.equal((await setup({ apiKey: () => "" })(request())).status, 503);
  assert.equal((await setup({ publishableKeys: () => [] })(request())).status, 503);
});
test("temporary public lookup forwards only query and page, and stops with a direct key", async () => {
  let key = "";
  const calls: string[] = [];
  const handler = setup({ apiKey: () => key, previousCatalogKey: "sb_publishable_old",
    fetcher: async (url: URL, init: RequestInit) => {
      calls.push(url.host);
      if (url.host === "apis.data.go.kr") return Response.json(payload([row()]));
      assert.equal(url.pathname, "/functions/v1/foods/search");
      assert.deepEqual(Object.fromEntries(url.searchParams), { q: "김밥", page: "2" });
      assert.deepEqual(init.headers, { apikey: "sb_publishable_old" });
      return Response.json({items: [], nextPage: 3, query: "김밥"});
    } });
  const req = new Request("https://example.test/foods/search?q=김밥&page=2&user=private",
    { headers: { apikey: "public-test-key", Authorization: "private" } });
  assert.equal((await handler(request("김밥", "wrong"))).status, 401);
  assert.equal((await (await handler(req)).json()).nextPage, 3);
  key = "direct";
  assert.equal((await handler(request())).status, 200);
  assert.deepEqual(calls, ["ckueipwreznrmwiuuegk.supabase.co", "apis.data.go.kr"]);
});
test("empty, overlong and repeated terms never reach MFDS", async () => {
  const handler = setup({ fetcher: async () => { throw new Error("Must not run"); } });
  assert.equal((await handler(request(" "))).status, 422);
  assert.equal((await handler(request("x".repeat(81)))).status, 422);
  assert.equal((await handler(new Request("https://example.test/foods/search?q=a&q=b", { headers: { apikey: "public-test-key" } }))).status, 422);
});
test("Korean text and encoded keys are sent once to the fixed official endpoint", async () => {
  const handler = setup({ apiKey: () => "test%2Bkey%3D", fetcher: async (url: URL, init: RequestInit) => {
    assert.equal(url.origin, "https://apis.data.go.kr");
    assert.equal(url.searchParams.get("serviceKey"), "test+key=");
    assert.equal(url.searchParams.get("FOOD_NM_KR"), "밥 & 국");
    assert.equal(new Headers(init.headers).get("apikey"), null);
    return Response.json(payload([row()]));
  } });
  assert.equal((await handler(request(" 밥 & 국 "))).status, 200);
});
test("repeated queries are cached and expire; concurrent queries coalesce", async () => {
  let calls = 0, clock = 0;
  const handler = setup({ now: () => clock, fetcher: async () => { calls++; return Response.json(payload([row()])); } });
  const first = await Promise.all([handler(request()), handler(request())]);
  assert.equal(first[0].status, 200); assert.equal(calls, 1);
  assert.equal((await handler(request())).headers.get("X-Food-Cache"), "hit");
  clock = 600_001; await handler(request()); assert.equal(calls, 2);
});
test("failed responses are not cached or returned as empty successful results", async () => {
  let calls = 0;
  const handler = setup({ fetcher: async () => { calls++; throw new Error("server-only-key in URL"); } });
  const res = await handler(request());
  assert.equal(res.status, 502); assert.ok(!(await res.text()).includes("server-only-key"));
  await handler(request()); assert.equal(calls, 2);
});
test("oversized responses and authentication errors upstream fail safely", async () => {
  assert.equal((await setup({ fetcher: async () => new Response("x".repeat(2_000_001)) })(request())).status, 502);
  assert.equal((await setup({ fetcher: async () => Response.json({ header: { resultCode: "30" } }) })(request())).status, 502);
});
test("burst limit applies to new upstream requests, not cache hits", async () => {
  let clock = 0;
  const handler = setup({ requestsPerMinute: 1, now: () => clock });
  assert.equal((await handler(request("김밥"))).status, 200);
  assert.equal((await handler(request("김밥"))).status, 200);
  assert.equal((await handler(request("쌀밥"))).status, 429);
  clock = 60_001; assert.equal((await handler(request("쌀밥"))).status, 200);
});
test("no private tables, arbitrary routes or client-supplied upstream URLs", async () => {
  assert.equal((await setup()(request("밥", "public-test-key", "/foods/anything"))).status, 404);
  assert.equal((await setup()(request("밥", "public-test-key", "/foods/health"))).status, 200);
});

test("pagination follows the official count even when duplicates and unusable rows are removed", async () => {
  const calls: string[] = [];
  const handler = setup({ fetcher: async (url: URL) => {
    const page = url.searchParams.get("pageNo")!;
    calls.push(page);
    const first = row({ FOOD_CD: "100g", FOOD_NM_KR: "신라면건면", SERVING_SIZE: "100g" });
    const second = row({ FOOD_CD: "120g", FOOD_NM_KR: "신라면건면", SERVING_SIZE: "120g" });
    return Response.json({ response: { header: { resultCode: "00" }, body: {
      totalCount: "31",
      items: page === "1" ? [first, first, row({ AMT_NUM1: "-" })] : [second],
    } } });
  } });
  const first = await (await handler(request("신라면"))).json();
  assert.deepEqual(first.items.map((food: { id: string }) => food.id), ["mfds:100g"]);
  assert.equal(first.nextPage, 2);
  const next = await (await handler(pagedRequest("신라면", "2"))).json();
  assert.deepEqual(next.items.map((food: { id: string }) => food.id), ["mfds:120g"]);
  assert.equal(next.nextPage, null);
  assert.equal((await handler(pagedRequest("신라면", "2"))).headers.get("X-Food-Cache"), "hit");
  assert.deepEqual(calls, ["1", "2"]);
});

test("spacing fallback is bounded and exact compact names sort before related products", async () => {
  const queries: string[] = [];
  const handler = setup({ fetcher: async (url: URL) => {
    const term = url.searchParams.get("FOOD_NM_KR")!;
    queries.push(term);
    return Response.json(payload(term === "신라면" ? [
      row({ FOOD_CD: "related", FOOD_NM_KR: "프리미엄 신라면 과자" }),
      row({ FOOD_CD: "exact", FOOD_NM_KR: "신라면" }),
    ] : []));
  } });
  const result = await (await handler(request("신  라면"))).json();
  assert.deepEqual(queries, ["신 라면", "신라면"]);
  assert.deepEqual(result.items.map((food: { id: string }) => food.id), ["mfds:exact", "mfds:related"]);
  assert.equal(result.query, "신라면");
  assert.equal(result.nextPage, null);
});

test("missing spaces recover the official product and preserve filtered pagination", async () => {
  const calls: string[] = [];
  const handler = setup({ fetcher: async (url: URL) => {
    const term = url.searchParams.get("FOOD_NM_KR")!;
    const page = url.searchParams.get("pageNo")!;
    calls.push(term + ":" + page);
    const exact = row({ FOOD_CD: "drink", FOOD_NM_KR: "더단백 드링크" });
    // The official lookup can return different, non-empty sets for different
    // spellings of the same query, even when the products share a name.
    if (term === "더단백 드링크") return Response.json(payload([exact]));
    if (term === "더단백드링크") return Response.json(payload([
      row({ FOOD_CD: "compact", FOOD_NM_KR: "더단백드링크" }),
    ]));
    if (term !== "더단백") return Response.json(payload([]));
    return Response.json({ response: { header: { resultCode: "00" }, body: {
      totalCount: "31",
      items: page === "1" ? [
        row({ FOOD_CD: "chips", FOOD_NM_KR: "더단백 팝칩" }),
        row({ FOOD_CD: "trailing", FOOD_NM_KR: "소이 더 단백 (드링크)" }),
        exact,
      ] : [row({ FOOD_CD: "chocolate", FOOD_NM_KR: "더단백 드링크 초코" })],
    } } });
  } });
  const spaced = await (await handler(request("더단백 드링크"))).json();
  const first = await (await handler(request("더단백드링크"))).json();
  assert.deepEqual(first.items, spaced.items);
  assert.deepEqual(first.items.map((food: { id: string }) => food.id), ["mfds:drink", "mfds:trailing"]);
  assert.equal(first.query, "더단백드링크");
  assert.equal(first.nextPage, 2);
  const next = await (await handler(pagedRequest(first.query, "2"))).json();
  assert.deepEqual(next.items.map((food: { id: string }) => food.id), ["mfds:chocolate"]);
  assert.equal(next.nextPage, null);
  assert.deepEqual(calls, ["더단백:1", "더단백:2"]);
});

test("only a single positive integer page may reach the upstream", async () => {
  const handler = setup({ fetcher: async () => { throw new Error("Must not run"); } });
  for (const page of ["", "0", "1.5", "-1", "9007199254740991"]) {
    assert.equal((await handler(pagedRequest("밥", page))).status, 422);
  }
  assert.equal((await handler(new Request("https://example.test/foods/search?q=rice&page=1&page=2", {
    headers: { apikey: "public-test-key" },
  }))).status, 422);
});
