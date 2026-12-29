import test from "node:test";
import assert from "node:assert/strict";
import { deflateSync } from "node:zlib";
import { koreanLookup } from "./korea_rest.ts";

test("C005 uses exact GTIN and the MFDS basis, preserves zero, rejects outages as misses", async t => {
  globalThis.Deno = {env:{get:k=>({
    SUPABASE_URL:"https://example.test",
    SUPABASE_PUBLISHABLE_KEYS:JSON.stringify({invalid:42, legacy:"legacy-key", default:"sb_publishable_test", alternate:"sb_publishable_alternate"})
  })[k]}};
  t.after(()=>{delete globalThis.Deno;});
  const code="8801007001647", gtin14="0"+code;
  const food={name:"제품",basis:230,unit:"ml",kcal:0,
    nutrients_z:deflateSync(JSON.stringify({su:0,na:12})).toString("base64")};
  let rows=[{gtin14,status:"found",food}], status=200;
  t.mock.method(globalThis,"fetch",async (url,opts)=>{
    assert.equal(url.searchParams.get("gtin14"),"eq."+gtin14);
    assert.equal(opts.headers.apikey,"sb_publishable_test");
    return Response.json(rows,{status});
  });
  const {item}=await koreanLookup(code);
  assert.equal(item.source,"mfds");
  assert.equal(item.kcal,0);
  assert.equal(item.basis,230);
  assert.deepEqual(item.nutrients,{su:0,na:12});
  for(const state of ["ambiguous","incomplete"]){
    rows=[{gtin14,status:state,food:null}];
    assert.deepEqual(await koreanLookup(gtin14),{status:state});
  }
  const label={name:"제품",manufacturer:"제조사",category:"음료",retired:true};
  const nutrition={basis:230,unit:"ml",kcal:0,nutrients:{c:0,p:0,f:0},year:2021,match:"name"};
  rows=[{gtin14,status:"incomplete",detail:{...label,nutrition}}];
  assert.deepEqual(await koreanLookup(code),{status:"incomplete",hint:{code,...label,reference:nutrition}});
  delete nutrition.nutrients.p;
  assert.deepEqual(await koreanLookup(code),{status:"incomplete",hint:{code,...label}});
  rows=[{gtin14,status:"found",food:null}];
  assert.equal((await koreanLookup(code)).status,"incomplete");
  rows=[{gtin14:"00000000000000",status:"found",food}];
  await assert.rejects(koreanLookup(code));
  rows=[];
  assert.deepEqual(await koreanLookup(code),{status:"not_found"});
  status=503;
  await assert.rejects(koreanLookup(code));
});
