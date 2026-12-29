import assert from "node:assert/strict";
import test from "node:test";
import {lookup,miss} from "./lookup.ts";

const code="8800000000008";
const absent={status:"not_found"};
const noLocal=async()=>absent;
const emptyOff=()=>Response.json({code,status:0},{status:404});
const emptyUsda=()=>Response.json({foods:[],totalHits:0});
const query=(platform,method)=>new URLSearchParams({code,platform,input_method:method});

test("a zero-padded GTIN14 can find a USDA UPC without dropping packaging indicators",async t=>{
  const upc = "016000275287";
  let terms=[];
  t.mock.method(globalThis,"fetch",async url=>{
    if(url.host!=="api.nal.usda.gov")return Response.json({code:url.pathname.split("/").at(-1).split(".")[0],status:0},{status:404});
    terms=url.searchParams.get("query").split(" OR ");
    if(!terms.includes(upc))return emptyUsda();
    return Response.json({foods:[{gtinUpc:upc, description:"Example",servingSizeUnit:"g",
      foodNutrients:[{nutrientId:1008,unitName:"KCAL",value:100}]}],totalHits:1});
  });
  const padded=await lookup(upc.padStart(14,"0"),noLocal,"demo");
  assert.equal(padded.status,"found");
  assert.equal(padded.item.code,"00016000275287");
  assert.equal((await lookup("10016000275284",noLocal,"demo")).status,"not_found");
  assert.deepEqual(terms,["10016000275284"]);
});

test("Korean label remains a hint on empty results or an upstream outage",async t=>{
  const local={status:"incomplete",hint:{code,name:"제품",manufacturer:"",category:"",retired:true}};
  let usda=emptyUsda;
  t.mock.method(globalThis,"fetch",async url=>url.host==="api.nal.usda.gov"?usda():emptyOff());
  for(const reply of [emptyUsda,()=>Response.error()]){
    usda=reply;
    const result=await lookup(code,async()=>local,"demo");
    assert.deepEqual(result,local);
    assert.equal(miss(query("web","manual"),result),null);
  }
});

test("counts only verified misses with a known input route",()=>{
  for (const platform of ["app","web"]) for (const method of ["scan","manual"]) {
    const params=query(platform,method);
    assert.deepEqual(miss(params,absent),{gtin14:"08800000000008",platform,input_method:method});
    for(const status of ["ambiguous","incomplete","found"]) assert.equal(miss(params,{status}), null);
    params.set("code","8800000000007");
    assert.equal(miss(params,absent),null);
  }
  assert.equal(miss(new URLSearchParams({code}),absent),null);
  assert.equal(miss(query("app","other"),absent),null);
});

test("normal absence differs from conflicts, malformed data and provider failures",async t=>{
  let off=emptyOff, usda=emptyUsda;
  t.mock.method(globalThis,"fetch",async url=>url.host==="api.nal.usda.gov"?usda():off());
  const run=(local=noLocal)=>lookup(code,local,"demo");
  assert.deepEqual(await run(),absent);
  assert.equal((await run(async()=>({status:"ambiguous"}))).status,"ambiguous");
  assert.equal((await run(async()=>({status:"incomplete"}))).status,"incomplete");
  await assert.rejects(run(async()=>{throw Error("timeout");}));
  off=()=>Response.json({product:{code,nutriments:{}}});
  assert.equal((await run()).status,"incomplete");
  for(const status of [200,404,429,502]){
    off=()=>Response.json({},{status});
    await assert.rejects(run());
  }
  off=emptyOff;
  usda=()=>Response.json({foods:[{gtinUpc:code}],totalHits:1});
  assert.equal((await run()).status,"incomplete");
  usda=()=>Response.json({foods:[{gtinUpc:code},{gtinUpc:code}],totalHits:2});
  assert.equal((await run()).status,"ambiguous");
  for(const data of [{},{foods:[]},{foods:[],totalHits:24},{foods:[{}],totalHits:1}]){
    usda=()=>Response.json(data);
    await assert.rejects(run());
  }
});

test("products keeps provider cache separate from per-request counts, excludes old clients and failures",async t=>{
  const key="sb_publishable_test";
  let handle;
  globalThis.Deno={
    env:{get:name=>({SUPABASE_PUBLISHABLE_KEYS:JSON.stringify({default:key}),
      SUPABASE_URL:"https://example.test",SUPABASE_SECRET_KEYS:'{"default":"sb_secret_test"}'})[name]},
    serve:fn=>{handle=fn;},
  };
  t.after(()=>{delete globalThis.Deno;});
  const events=[];
  let reads=0;
  t.mock.method(globalThis,"fetch",async (url,options)=>{
    const path=new URL(url).pathname;
    if(path==="/rest/v1/c005_barcode_map"){
      reads++;
      const gtin14 = new URL(url).searchParams.get("gtin14").slice(3);
      if(gtin14==="08801045890418" || gtin14==="00000088001081") {
        return Response.json([{gtin14, status:"ambiguous",
          report_no:gtin14==="08801045890418" ? "2001044505580" : null}]);
      }
      return Response.json([]);
    }
    if(path==="/rest/v1/rpc/record_barcode_miss"){
      assert.equal(options.headers.apikey,"sb_secret_test");
      events.push(JSON.parse(options.body));
      return new Response(null,{status:events.length===2?500:204});
    }
    if(path.startsWith("/api/v2/"))return emptyOff();
    return emptyUsda();
  });
  await import("./index.ts");
  const run=params=>handle(new Request("https://example.test/products?"+params,{headers:{apikey:key}}));
  assert.equal((await run("code=123&platform=app&input_method=scan")).status,422);
  const responses=await Promise.all([run(query("app","scan")),run(query("web","manual")),run("code="+code)]);
  for(const response of responses)assert.deepEqual(await response.json(),{item:null,status:"not_found"});
  await run(query("app","manual"));
  assert.equal(reads,1);
  const rice = await (await run("code=8801045890418&platform=app&input_method=scan")).json();
  assert.equal(rice.item,null);
  assert.equal(rice.reason,"name_mismatch");
  assert.equal(rice.hint.reference.kcal,145);
  assert.equal(rice.status,"incomplete");
  const multi = await (await run("code=88001081&platform=web&input_method=manual")).json();
  assert.equal(multi.item,null);
  assert.equal(multi.status,"ambiguous");
  assert.equal(multi.candidates.length,2);
  assert.equal(multi.candidates[0].code,"88001081");
  assert.equal(reads,3);
  assert.deepEqual(events,[
    {gtin14:"08800000000008",platform:"app",input_method:"scan"},
    {gtin14:"08800000000008",platform:"web",input_method:"manual"},
    {gtin14:"08800000000008",platform:"app",input_method:"manual"},
  ]);
});
