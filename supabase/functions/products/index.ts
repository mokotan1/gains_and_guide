import { off, usda, valid } from "./product.ts";

const cache = new Map<string, {until: number; item: unknown}>();
const pending = new Map<string, Promise<unknown>>();
const timestamps: number[] = [];
const headers = {"Cache-Control": "no-store", "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "apikey, content-type, x-client-info"};
function reply(item: unknown, status = 200) {
  return Response.json({item}, {status, headers});
}
async function read(url: URL) {
  const response = await fetch(url, {signal: AbortSignal.timeout(4000), redirect: "error",
    headers: {Accept:"application/json","User-Agent":"GainsAndGuide/1.2.23 (Android; com.example.gains_and_guide)"}});
  if (!response.ok) {
    await response.body?.cancel();
    if (response.status === 404) return null;
    throw new Error("Unavailable");
  }
  return await response.json();
}

async function lookup(code: string) {
  let unavailable = false;
  const url = new URL("https://world.openfoodfacts.org/api/v2/product/"+code+".json");
  url.searchParams.set("fields","code,product_name_ko,product_name,nutriments,product_quantity_unit,quantity");
  try {
    const data = await read(url);
    const product = data?.product && off(data.product,code);
    if (product) return product;
  } catch { unavailable = true; }
  const fdc = new URL("https://api.nal.usda.gov/fdc/v1/foods/search");
  const variants = new Set([code,code.padStart(14,"0"),code.padStart(13,"0")]);
  if (code.length === 13 && code.startsWith("0")) variants.add(code.slice(1));
  fdc.search = new URLSearchParams({api_key:Deno.env.get("USDA_API_KEY") || "DEMO_KEY",
    dataType:"Branded", pageSize:"20", query:[...variants].join(" OR ")}).toString();
  const data = await read(fdc);
  if (!Array.isArray(data?.foods)) throw new Error("No response");
  const product = usda(data.foods,code);
  if (!product && unavailable) throw new Error("Incomplete");
  return product;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null,{headers,status:204});
  if (req.method !== "GET") return reply(null,405);
  const key = req.headers.get("apikey");
  if (!key?.startsWith("sb_publishable_") ||
      !Object.values(JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}")).includes(key)) {
    return reply(null,401);
  }
  const code = new URL(req.url).searchParams.get("code") ?? "";
  if (!valid(code)) return reply(null,422);
  const now = Date.now();
  const hit = cache.get(code);
  if (hit && hit.until > now) return reply(hit.item);
  let task = pending.get(code);
  if (!task) {
    while (timestamps.length && timestamps[0] <= now-60000) timestamps.shift();
    if (timestamps.length >= 15) return reply(null,429);
    timestamps.push(now);
    task = lookup(code);
    pending.set(code,task);
  }
  try {
    const item = await task;
    if (cache.size >= 256) cache.delete(cache.keys().next().value!);
    cache.set(code,{item,until:now+(item ? 3600000 : 60000)});
    return reply(item);
  } catch {
    // Never expose provider URLs or secrets.
    return reply(null,502);
  } finally {
    if (pending.get(code) === task) pending.delete(code);
  }
});
