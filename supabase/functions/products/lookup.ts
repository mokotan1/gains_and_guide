import { off, same, usda, valid } from "./product.ts";
import type { Hint, Review } from "./korea.ts";

export type Lookup = {status:"found"; item:unknown} |
  ({status:"not_found"|"ambiguous"|"incomplete"; item?:null} & Review);

async function read(url: URL, allowMissing = false) {
  const response = await fetch(url, {signal: AbortSignal.timeout(3500), redirect: "error",
    headers: {Accept:"application/json","User-Agent":"GainsAndGuide/1.2.29 (Android and web)"}});
  if (!response.ok && !(allowMissing && response.status === 404)) {
    await response.body?.cancel();
    throw new Error("Unavailable");
  }
  const data = await response.json();
  if (!response.ok && data?.status !== 0) throw new Error("Invalid response");
  return data;
}

export async function lookup(code: string, korea: (code:string)=>Promise<Lookup>, apiKey:string): Promise<Lookup> {
  let unavailable = false;
  let incomplete = false;
  let hint:Hint | undefined;
  try {
    const local = await korea(code);
    if (local.status === "found" || local.status === "ambiguous" ||
        local.reason === "name_mismatch") return local;
    incomplete = local.status !== "not_found";
    if (local.status === "incomplete") hint = local.hint;
  } catch { unavailable = true; }

  const url = new URL("https://world.openfoodfacts.org/api/v2/product/"+code+".json");
  url.searchParams.set("fields","code,product_name_ko,product_name,nutriments,product_quantity_unit,quantity");
  try {
    const data = await read(url, true);
    if (data?.product && same(data.product.code,code)) {
      const item = off(data.product,code);
      if (item) return {status:"found",item};
      incomplete = true;
    } else if (data?.status !== 0 || data.product || !same(data.code,code)) {
      unavailable = true;
    }
  } catch { unavailable = true; }

  const fdc = new URL("https://api.nal.usda.gov/fdc/v1/foods/search");
  // USDA may index a UPC as 12 digits even when a scanner returns GTIN-14.
  // Only vary leading zeroes; nonzero packaging indicators must be retained.
  const variants = new Set([code]);
  const gtin = code.padStart(14, "0");
  for (const width of [14, 13, 12, 8]) {
    const candidate = gtin.slice(-width);
    if (same(candidate, code)) variants.add(candidate);
  }
  fdc.search = new URLSearchParams({api_key:apiKey,
    dataType:"Branded", pageSize:"20", query:[...variants].join(" OR ")}).toString();
  const data = await read(fdc).catch(()=>null);
  if (!Array.isArray(data?.foods)) {
    // An external outage must not hide existing Korean label evidence.
    if (hint) return {status:"incomplete",hint};
    throw new Error("No response");
  }
  const exact = data.foods.filter((row:Record<string,unknown>)=>same(row?.gtinUpc,code));
  if (exact.length > 1) return {status:"ambiguous"};
  const item = usda(exact,code);
  if (item) return {status:"found",item};
  if (incomplete || exact.length) return hint ? {status:"incomplete",hint} : {status:"incomplete"};
  if (unavailable || data.totalHits !== data.foods.length ||
      data.foods.some((row:Record<string,unknown>)=>typeof row?.gtinUpc !== "string" || !valid(row.gtinUpc))) {
    throw new Error("Unconfirmed");
  }
  return {status:"not_found"};
}

type Miss = {gtin14:string; platform:"app"|"web"; input_method:"manual"|"scan"};
export function miss(params:URLSearchParams, result:Lookup):Miss | null {
  const code=params.get("code") ?? "";
  const platform=params.get("platform"), input_method=params.get("input_method");
  if (result.status !== "not_found" || !valid(code) ||
      (platform !== "app" && platform !== "web") ||
      (input_method !== "scan" && input_method !== "manual")) return null;
  return {gtin14:code.padStart(14,"0"),platform,input_method};
}

export async function recordMiss(event:Miss, origin:string, key:string) {
  // Only the server can increment counts. Never forward request headers or the raw URL.
  const headers:Record<string,string> = {apikey:key,"Content-Type":"application/json"};
  if (!key.startsWith("sb_secret_")) headers.Authorization = "Bearer "+key;
  const response = await fetch(origin+"/rest/v1/rpc/record_barcode_miss", {
    method:"POST", headers, body:JSON.stringify(event), redirect:"error", signal:AbortSignal.timeout(1400)
  });
  await response.body?.cancel();
  if (!response.ok) throw new Error("Report failed");
}
