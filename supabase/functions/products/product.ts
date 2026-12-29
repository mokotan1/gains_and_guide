type Nutrients = Record<string, number>;
type Product = {
  code: string; source: "off" | "usda"; name: string; unit: "g" | "ml";
  kcal: number; nutrients: Nutrients;
};
type Row = Record<string, unknown>;

function amount(v: unknown) {
  if (typeof v !== "number" && !(typeof v === "string" && /^\d+(\.\d+)?$/.test(v))) return;
  const n = Number(v);
  if (Number.isFinite(n) && n >= 0 && n < 1000000) return n;
}
function nameOf(...values: unknown[]) {
  for (const v of values) if (typeof v === "string" && v.trim()) return v.trim().slice(0, 160);
}
export function valid(code: string) {
  if (!/^(?:\d{8}|\d{12,14})$/.test(code) || /^0+$/.test(code)) return false;
  return [...code].reverse().reduce((sum, digit, i) =>
    sum + Number(digit) * (i % 2 ? 3 : 1), 0) % 10 === 0;
}
export function same(a: unknown, b: string) {
  return typeof a === "string" && valid(a) && a.padStart(14,"0") === b.padStart(14,"0");
}
export function off(row: Row, code: string): Product | null {
  if (!same(row.code, code)) return null;
  const name = nameOf(row.product_name_ko, row.product_name);
  const n = row.nutriments as Row;
  if (!name || !n) return null;
  const kj = amount(n["energy-kj_100g"]);
  const kcal = amount(n["energy-kcal_100g"]) ?? (kj == null ? undefined : kj / 4.184);
  if (kcal == null) return null;
  const nutrients: Nutrients = {};
  for (const [key,id] of Object.entries({proteins:"p", carbohydrates:"c", fat:"f", sugars:"su",
    "saturated-fat":"sf","trans-fat":"tf", fiber:"fi", sodium:"na", cholesterol:"ch",
    calcium:"ca", iron:"fe", potassium:"k"})) {
    const v = amount(n[key+"_100g"]);
    if (v != null) nutrients[id] = ["na","ch","ca","fe","k"].includes(id) ? v * 1000 : v;
  }
  const liquid = /^(ml|l|cl|dl)$/i.test(String(row.product_quantity_unit)) ||
    /\d\s*(ml|cl|l)\b/i.test(String(row.quantity ?? ""));
  return {code, source:"off", name, unit:liquid ? "ml":"g", kcal, nutrients};
}

const ids: Record<string, [string,string]> = {
  1008:["kcal","KCAL"],1003:["p","G"],1004:["f","G"],1005:["c","G"],
  2000:["su","G"],1079:["fi","G"],1258:["sf","G"],1257:["tf","G"],
  1253:["ch","MG"],1093:["na","MG"],1087:["ca","MG"],1089:["fe","MG"],1092:["k","MG"]
};

export function usda(rows: Row[], code: string): Product | null {
  for (const row of rows) {
    const name = nameOf(row.description);
    if (!same(row.gtinUpc,code) || !name || !Array.isArray(row.foodNutrients)) continue;
    const values: Nutrients = {};
    for (const entry of row.foodNutrients) {
      const spec = ids[entry.nutrientId];
      const v = amount(entry.value);
      if (spec && v != null && String(entry.unitName).toUpperCase() === spec[1]) values[spec[0]] = v;
    }
    const {kcal, ...nutrients} = values;
    if (kcal == null) continue;
    const unit = /^(ml|mlt)$/i.test(String(row.servingSizeUnit)) ? "ml" : "g";
    return {code, source:"usda", name, unit, kcal, nutrients};
  }
  return null;
}
