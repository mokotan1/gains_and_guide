import { valid } from "./product.ts";
import { koreanLookup } from "./korea_rest.ts";
import { lookup, miss, recordMiss, type Lookup } from "./lookup.ts";
import { isPublishableKey, parsePublishableKeys } from "../_shared/publishable_keys.ts";

const cache = new Map<string, {until:number; result:Lookup}>();
const pending = new Map<string, Promise<Lookup>>();
const timestamps:number[] = [];
const writes:number[] = [];
const headers = {"Cache-Control":"no-store", "Access-Control-Allow-Origin":"*",
  "Access-Control-Allow-Headers":"apikey, content-type, x-client-info"};

function error(status:number) {
  return Response.json({item:null}, {status,headers});
}
function permit(events:number[], limit:number) {
  const now = Date.now();
  while (events.length && events[0] <= now-60000) events.shift();
  if (events.length >= limit) return false;
  events.push(now);
  return true;
}
async function resolveProduct(code:string) {
  const hit = cache.get(code);
  if (hit && hit.until > Date.now()) return hit.result;
  const task = pending.get(code);
  if (task) return task;
  if (!permit(timestamps,15)) return null;
  const request = lookup(code, koreanLookup, Deno.env.get("USDA_API_KEY") || "DEMO_KEY");
  pending.set(code,request);
  try {
    const result = await request;
    if (cache.size >= 256) cache.delete(cache.keys().next().value!);
    cache.set(code,{result,until:Date.now()+(result.status==="found" ? 3600000 : 60000)});
    return result;
  } finally {
    pending.delete(code);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null,{headers,status:204});
  if (req.method !== "GET") return error(405);
  const key = req.headers.get("apikey");
  if (!isPublishableKey(key) || !parsePublishableKeys(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")).includes(key)) {
    return error(401);
  }
  const params = new URL(req.url).searchParams;
  const code = params.get("code") ?? "";
  if (!valid(code)) return error(422);
  try {
    const result = await resolveProduct(code);
    if (!result) return error(429);
    // Count each explicit lookup, even when providers shared a cached result.
    const event = miss(params,result);
    if (event) {
      if (!permit(writes,60)) return error(429);
      try {
        const origin = Deno.env.get("SUPABASE_URL");
        const secret = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default ||
          Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
        if (!origin || !secret) throw new Error();
        await recordMiss(event,origin,secret);
      } catch {
        console.warn("Barcode miss counter unavailable");
      }
    }
    const review = result.status === "found" ? {} : {
      reason: result.reason,
      hint: result.status === "incomplete" ? result.hint : undefined,
      candidates: result.status === "ambiguous" ? result.candidates : undefined,
    };
    return Response.json({item:result.item ?? null,status:result.status,...review},{headers});
  } catch {
    return error(502);
  }
});
