import assert from "node:assert/strict";
import test from "node:test";
import reviews from "./reviews.json" with {type:"json"};
import {koreanLookup} from "./korea_rest.ts";
import {lookup, miss} from "./lookup.ts";
import {valid} from "./product.ts";

test("pinned review entries never become confirmed foods or missed products", async t => {
  globalThis.Deno = {env:{get:k=>({
    SUPABASE_URL:"https://example.test", SUPABASE_PUBLISHABLE_KEYS:'{"default":"sb_publishable_test"}'
  })[k]}};
  t.after(()=>{delete globalThis.Deno;});
  let report_no;
  let calls = 0;
  t.mock.method(globalThis,"fetch", async url=>{
    calls++;
    assert.equal(url.hostname, "example.test");
    const gtin14 = url.searchParams.get("gtin14").slice(3);
    return Response.json([{gtin14,status:"ambiguous",report_no}]);
  });
  const run = async (code, report) => {
    report_no = report;
    const result = await lookup(code, koreanLookup, "");
    assert.equal(result.item, undefined);
    assert.equal(miss(new URLSearchParams({platform:"app",input_method:"scan",code}), result), null);
    return result;
  };
  const rice = await run("8801045890418","2001044505580");
  assert.equal(rice.status, "incomplete");
  assert.equal(rice.hint.name,"맛있는 오뚜기밥");
  assert.equal(rice.hint.reference.basis,100);
  assert.equal(rice.hint.reference.kcal,145);
  assert.deepEqual(await run("8801045890418",null), {status:"ambiguous"});
  for(const [code,[report,id]] of Object.entries(reviews.mismatches)){
    assert.ok(valid(code));
    const r = await run(code,report);
    assert.equal(r.reason,"name_mismatch");
    assert.equal(r.status,id ? "incomplete" : "ambiguous");
    if (id) assert.equal(r.hint.reference.match,"report");
  }
  for(const [code,[report,ids]] of Object.entries(reviews.choices)){
    assert.ok(valid(code));
    const r=await run(code,report);
    assert.equal(r.reason,"multiple");
    assert.equal(r.candidates.length,ids.length);
    assert.ok(r.candidates.every(h=>h.code===code && !h.retired && h.reference.match==="report"));
  }
  assert.equal(calls,2+Object.keys(reviews.mismatches).length+Object.keys(reviews.choices).length);
});
