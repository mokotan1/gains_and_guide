import { valid } from "./product.ts";
import reviews from "./reviews.json" with {type: "json"};

type KoreanItem = {
  source: "mfds"; code: string; name: string; unit: "g" | "ml";
  basis: number; kcal: number; nutrients: Record<string, unknown>;
  manufacturer: string | null; sourceDate: string | null;
};
export type Hint = {
  code:string; name:string; manufacturer:string; category:string; retired:boolean;
  reference?:{basis:number; unit:"g"|"ml"; kcal:number;
    nutrients:{c:number;p:number;f:number}; year:number; match:"report"|"name"};
};
export type Review = {
  reason?: "name_mismatch" | "multiple";
  hint?: Hint;
  candidates?: Hint[];
};
type Result = {status: "found"; item: KoreanItem} |
  ({status: "not_found" | "ambiguous" | "incomplete"} & Review);

function hintOf(row: Record<string, unknown>, code:string): Hint | undefined {
  if (!row || typeof row.name !== "string" || !row.name.trim() ||
      typeof row.manufacturer !== "string" || typeof row.category !== "string" ||
      typeof row.retired !== "boolean") return;
  const {name,manufacturer,category,retired}=row;
  const hint:Hint={code,name,manufacturer,category,retired};
  const ref=row.nutrition as Hint["reference"];
  if (ref && ["report","name"].includes(ref.match) && Number.isInteger(ref.year) &&
      ref.year>=2021 && ref.year<=2026 && ["g","ml"].includes(ref.unit) &&
      ref.basis>0 && ref.basis<=10000 && ref.kcal<=9.2*ref.basis &&
      [ref.basis,ref.kcal,ref.nutrients?.c,ref.nutrients?.p,ref.nutrients?.f].every(v=>Number.isFinite(v)&&v>=0))
    hint.reference=ref;
  return hint;
}

// The generated index only applies to unresolved rows of the same snapshot.
// Never replace a confirmed item or infer a product from an absent barcode.
function reviewConflict(code: string, gtin: string, report: unknown): Result {
  const {mismatches, choices, labels} = reviews as unknown as {
    mismatches: Record<string, [string, string | null]>;
    choices: Record<string, [string | null, string[]]>;
    labels: Record<string, Record<string, unknown>>;
  };
  const alias = mismatches[gtin];
  if (alias && alias[0] === report) {
    const hint = alias[1] ? hintOf(labels[alias[1]], code) : undefined;
    return hint?.reference
      ? {status:"incomplete", reason:"name_mismatch", hint}
      : {status:"ambiguous", reason:"name_mismatch"};
  }
  const group = choices[gtin];
  if (group && group[0] === report) {
    const candidates = group[1].map(id => hintOf(labels[id], code));
    if (candidates.length >= 2 && candidates.length <= 8 &&
        candidates.every((h): h is Hint => !!h?.reference)) {
      return {status:"ambiguous", reason:"multiple", candidates};
    }
  }
  return {status:"ambiguous"};
}

async function unpack(value: string) {
  const bytes = Uint8Array.from(atob(value), c => c.charCodeAt(0));
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("deflate"));
  const reader = stream.getReader();
  const decoder = new TextDecoder("utf-8", {fatal: true});
  let json = "", size = 0;
  while (true) {
    const chunk = await reader.read();
    if (chunk.done) break;
    size += chunk.value.length;
    if (size > 48000) {
      await reader.cancel();
      throw new Error("Oversize nutrient profile");
    }
    json += decoder.decode(chunk.value, {stream: true});
  }
  const nutrients = JSON.parse(json + decoder.decode());
  if (!nutrients || typeof nutrients !== "object" || Array.isArray(nutrients)) {
    throw new Error("Invalid nutrient profile");
  }
  return nutrients;
}

// One indexed join, using the same read-only privileges as public food search.
export async function koreanLookup(code: string): Promise<Result> {
  if (!valid(code)) throw new Error("Invalid barcode");
  const keys = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}");
  const apikey = Object.values(keys).find((k): k is string =>
    typeof k === "string" && k.startsWith("sb_publishable_"));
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
  const rows = await res.json();
  if (!Array.isArray(rows)) throw new Error("Invalid catalog response");
  if (!rows.length) return {status: "not_found"};
  const row = rows[0];
  if (rows.length !== 1 || row?.gtin14 !== gtin) throw new Error("Mismatched barcode");
  if (row.status === "incomplete") {
    const hint=hintOf(row.detail,code);
    return hint ? {status:"incomplete",hint} : {status:"incomplete"};
  }
  if (row.status === "ambiguous") return reviewConflict(code, gtin, row.report_no);
  if (row.status !== "found") throw new Error("Unknown mapping state");
  const f = row.food;
  if (!f?.name?.trim() || !["g", "ml"].includes(f.unit) || !Number.isFinite(f.basis) ||
      f.basis <= 0 || !Number.isFinite(f.kcal) || f.kcal < 0 || !f.nutrients_z) {
    return {status: "incomplete"};
  }
  return {status: "found", item: {
    code, source: "mfds", name: f.name, unit: f.unit, basis: f.basis, kcal: f.kcal,
    manufacturer: f.manufacturer, sourceDate: f.source_date, nutrients: await unpack(f.nutrients_z),
  }};
}
