import { valid } from "./product.ts";
import { decodeKoreanRows } from "./korea.ts";
import { parsePublishableKeys } from "../_shared/publishable_keys.ts";

// One indexed join, using the same read-only privileges as public food search.
export async function koreanLookup(code: string) {
  if (!valid(code)) throw new Error("Invalid barcode");
  const [apikey] = parsePublishableKeys(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS"));
  if (!apikey) throw new Error("Catalog key missing");
  const url = new URL("/rest/v1/c005_barcode_map", Deno.env.get("SUPABASE_URL"));
  const gtin = code.padStart(14, "0");
  url.searchParams.set("gtin14", "eq." + gtin);
  url.searchParams.set("select",
    "gtin14,status,report_no,food:mfds_food_catalog(name,unit,basis,kcal,nutrients_z,manufacturer,source_date),"+
    "detail:c005_product_details(name,manufacturer,category,retired,nutrition)");
  const res = await fetch(url, {
    headers: {apikey}, signal: AbortSignal.timeout(1800), redirect: "error",
  });
  if (res.status !== 200) {
    await res.body?.cancel();
    throw new Error("Catalog unavailable");
  }
  return decodeKoreanRows(code, await res.json());
}
