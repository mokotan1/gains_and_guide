export const meals = { breakfast: '아침', lunch: '점심', dinner: '저녁', snack: '간식' } as const;
export type Meal = keyof typeof meals;
export const mealIds = Object.keys(meals) as Meal[];
export const nutrientInfo = {
  c: ['탄수화물', 'g'],
  p: ['단백질', 'g'],
  f: ['지방', 'g'],
  su: ['당류', 'g'],
  fi: ['식이섬유', 'g'],
  sf: ['포화지방', 'g'],
  tf: ['트랜스지방', 'g'],
  ch: ['콜레스테롤', 'mg'],
  na: ['나트륨', 'mg'],
  ca: ['칼슘', 'mg'],
  fe: ['철', 'mg'],
  ph: ['인', 'mg'],
  k: ['칼륨', 'mg'],
  va: ['비타민 A', 'μg RAE'],
  re: ['레티놀', 'μg'],
  bc: ['베타카로틴', 'μg'],
  b1: ['비타민 B1', 'mg'],
  b2: ['비타민 B2', 'mg'],
  b3: ['니아신', 'mg'],
  vc: ['비타민 C', 'mg'],
  vd: ['비타민 D', 'μg'],
  w: ['수분', 'g'],
  as: ['회분', 'g'],
} as const;
export type Nutrient = keyof typeof nutrientInfo;
// Keep in sync with lib/features/nutrition/domain/nutrient_reference.dart.
export const references: Partial<Record<Nutrient, [number, string]>> = {
  p: [65, '권장'],
  fi: [30, '충분'],
  na: [2300, '줄이기 기준'],
  ca: [800, '권장'],
  fe: [8, '권장'],
  ph: [650, '권장'],
  k: [3500, '충분'],
  va: [800, '권장'],
  b1: [1.2, '권장'],
  b2: [1.5, '권장'],
  b3: [14, '권장'],
  vc: [100, '권장'],
  vd: [10, '충분'],
};
export const nutrientIds = Object.keys(nutrientInfo) as Nutrient[];
export const macros = ['c', 'p', 'f'] as const;
export type Nutrients = Partial<Record<Nutrient, number>> & {
  _e?: Partial<Record<Nutrient, [number, number, number, number, string, string]>>;
  _r?: Partial<Record<Nutrient | 'kcal', [number, number]>>;
  _rs?: string;
};
export type Food = {
  id: string;
  name: string;
  unit: 'g' | 'ml' | '회';
  basis: number;
  kcal: number;
  portion?: number;
  nutrients: Nutrients;
  source: string;
  manufacturer?: string;
  sourceDate?: string;
  barcode?: string;
  custom?: boolean;
};
export type Entry = {
  id: string;
  date: string;
  meal: Meal;
  food: Food;
  quantity: number;
  created: number;
  version: number;
};
export type Body = {
  date: string;
  kind: 'heightWeight' | 'measuredBmr' | 'fatFreeMass' | 'bodyFatPercent' | 'weightOnly';
  weight?: number;
  muscle?: number;
  height?: number;
  age?: number;
  sex?: 'male' | 'female';
  value?: number;
};
export type Settings = {
  mode: 'fixed' | 'fixedPlusExercise' | 'expenditureMinusDeficit';
  fixed?: number;
  factor: number;
  deficit: number;
};
export type Activity = {
  steps?: number;
  life?: number;
  exercise?: number;
  sleep?: number;
  water?: number;
  caffeine?: number;
  alcohol?: number;
  fatigue?: number;
  soreness?: number;
  fastingWeight?: number;
};
export const defaults: Settings = { mode: 'expenditureMinusDeficit', factor: 1.3, deficit: 300 };
export const fmt = (value: number, digits = 1) =>
  value.toLocaleString('ko-KR', { maximumFractionDigits: digits });
export function dayKey(d = new Date()) {
  return [
    d.getFullYear(),
    String(d.getMonth() + 1).padStart(2, '0'),
    String(d.getDate()).padStart(2, '0'),
  ].join('-');
}
export function shiftDay(date: string, by: number) {
  const d = new Date(date + 'T12:00:00');
  d.setDate(d.getDate() + by);
  return dayKey(d);
}
export function amount(raw: string) {
  if (!raw.trim()) return undefined;
  return /^\d+(?:\.\d+)?$/.test(raw.trim()) ? Number(raw) : NaN;
}
export const inRange = (value: number | undefined, min: number, max: number) =>
  value !== undefined && Number.isFinite(value) && value >= min && value <= max;

// A hidden, unfinished deficit must not block fixed targets or overwrite the saved deficit.
export function targetDeficit(raw: string, mode: Settings['mode'], saved: number) {
  const value = amount(raw);
  if (value !== undefined && Number.isInteger(value) && inRange(value, 0, 1000)) return value;
  return mode === 'expenditureMinusDeficit' ? undefined : saved;
}

// Decimal quantities can land a few floating-point steps below a half kcal.
// Keep fractions until display or the final daily sum, as in Flutter.
function correctHalfKcal(value: number) {
  const half = Math.floor(value) + 0.5;
  return value < half && half - value <= 2 * Number.EPSILON * Math.abs(value) ? half : value;
}

export function bmr(body?: Body): number | undefined {
  if (!body) return;
  const { kind, weight, muscle, height, age, sex, value } = body;
  if (
    [weight, muscle, height, age, value].some(
      (n) => n !== undefined && !(Number.isFinite(n) && n > 0),
    ) ||
    (weight && muscle && muscle > weight)
  )
    return;
  if (kind === 'measuredBmr') return value;
  if (kind === 'heightWeight' && height && weight && sex && age && Number.isInteger(age) && age >= 19) {
    const result = 10 * weight + 6.25 * height - 5 * age + (sex === 'male' ? 5 : -161);
    if (result > 0) return result;
  }
  if (kind === 'fatFreeMass' && value && (!weight || value <= weight)) return 500 + 22 * value;
  if (kind === 'bodyFatPercent' && value && value < 100 && weight)
    return 500 + 22 * weight * (1 - value / 100);
}
export function strengthEstimate(sets: number, kg?: number) {
  if (!kg || sets <= 0) return 0;
  return ((3.5 - 1) * kg * Math.min(120, Math.max(10, sets * 3))) / 60;
}
export function energy(
  body: Body | undefined,
  settings: Settings,
  activity: Activity,
  sets: number,
  intake: number,
  date: string,
  now: Date,
  weight = body?.weight,
) {
  const resting = bmr(body);
  const strength = strengthEstimate(sets, weight);
  const exercise = activity.exercise ?? strength;
  const baseline = resting === undefined ? undefined : resting * (settings.factor - 1);
  const life = activity.life ?? baseline;
  const projected = resting === undefined ? undefined : resting + (life ?? 0) + exercise;
  const today = dayKey(now);
  const start = new Date(date + 'T00:00:00').getTime();
  const end = new Date(shiftDay(date, 1) + 'T00:00:00').getTime();
  const elapsed = date === today ? (now.getTime() - start) / (end - start) : 1;
  const soFar =
    resting === undefined || date > today
      ? undefined
      : resting * elapsed + (activity.life ?? (baseline ?? 0) * elapsed) + exercise;
  let target = settings.fixed;
  if (settings.mode === 'fixedPlusExercise' && target !== undefined)
    target = Math.round(target + exercise);
  if (settings.mode === 'expenditureMinusDeficit' && projected !== undefined)
    target = Math.max(Math.round(resting!), Math.round(projected - settings.deficit));
  return {
    resting,
    strength,
    exercise,
    life,
    projected,
    soFar,
    target,
    left: target === undefined ? undefined : target - intake,
    protein: weight ? weight * 1.6 : undefined,
  };
}
export function kcal(entry: Pick<Entry, 'food' | 'quantity'>) {
  const { food, quantity } = entry;
  return correctHalfKcal((food.kcal * quantity) / food.basis);
}
export function macroEnergy(n: Nutrients) {
  return n.c === undefined || n.p === undefined || n.f === undefined
    ? undefined
    : (n.c + n.p) * 4 + n.f * 9;
}
export function checkLabel(food: Food) {
  const calculated = macroEnergy(food.nutrients);
  if (calculated === undefined) return false;
  const gap = Math.abs(calculated - food.kcal);
  return gap > 30 && gap > food.kcal * 0.35;
}
export function validFood(f: Food, qty: number) {
  return !!f.name.trim() && f.name.length <= 200 && validPortion(f, qty);
}

// A draft can display a calorie preview before the user has named the food.
export function validPortion(f: Food, qty: number) {
  return (
    ['g', 'ml', '회'].includes(f.unit) &&
    inRange(f.basis, 0.000001, 1e7) &&
    inRange(f.kcal, 0, 1e7) &&
    inRange(qty, 0.000001, 1e7) &&
    (f.portion === undefined || inRange(f.portion, 0.000001, 1e7)) &&
    inRange(kcal({ food: f, quantity: qty }), 0, 2147483647) &&
    nutrientIds.every((id) => f.nutrients[id] === undefined || inRange(f.nutrients[id], 0, 1e8))
  );
}
// Match the app's compensated summation for repeated small servings.
class CalorieSum {
  value = 0;
  private error = 0;
  add(amount: number) {
    const adjusted = amount - this.error;
    const next = this.value + adjusted;
    this.error = next - this.value - adjusted;
    this.value = next;
  }
}

export function totals(entries: Entry[]) {
  const calories = new CalorieSum(), low = new CalorieSum(), high = new CalorieSum();
  const grams: Nutrients = {};
  const estimated = new Set<Nutrient>(),
    missing = new Set<Nutrient>();
  const bounds: Partial<Record<Nutrient, [number, number]>> = {};
  for (const e of entries) {
    const n = e.food.nutrients,
      scale = e.quantity / e.food.basis,
      k = kcal(e);
    calories.add(k);
    low.add(k * (n._r?.kcal?.[0] ?? 1));
    high.add(k * (n._r?.kcal?.[1] ?? 1));
    for (const id of nutrientIds) {
      const fallback = n[id] === undefined ? n._e?.[id] : undefined;
      const value = n[id] ?? fallback?.[0];
      if (value === undefined) {
        missing.add(id);
        continue;
      }
      if (fallback) estimated.add(id);
      grams[id] = (grams[id] ?? 0) + value * scale;
      const pair = bounds[id] ?? [0, 0];
      pair[0] += (fallback?.[1] ?? value * (n._r?.[id]?.[0] ?? 1)) * scale;
      pair[1] += (fallback?.[2] ?? value * (n._r?.[id]?.[1] ?? 1)) * scale;
      bounds[id] = pair;
    }
  }
  let shares: number[] | undefined;
  if (macroEnergy(grams)) {
    // Match Flutter's scaling, sum order and tie-break (protein, fat, carbs).
    const largest = Math.max(grams.c!, grams.p!, grams.f!);
    const energy = macros.map((id) => (grams[id]! / largest) * (id === 'f' ? 9 : 4));
    const order = [1, 2, 0];
    const total = order.reduce((sum, i) => sum + energy[i], 0);
    const exact = energy.map((v) => (v / total) * 100);
    const rounded = exact.map(Math.floor);
    order.sort((a, b) => exact[b] - rounded[b] - (exact[a] - rounded[a]));
    for (const i of order.slice(0, 100 - rounded.reduce((a, b) => a + b, 0))) rounded[i]++;
    shares = rounded;
  }
  return {
    calories: Math.round(correctHalfKcal(calories.value)),
    low: correctHalfKcal(low.value),
    high: correctHalfKcal(high.value),
    grams,
    shares,
    estimated,
    missing,
    bounds,
  };
}
export function validBarcode(value: string) {
  if (!/^(?:\d{8}|\d{12,14})$/.test(value)) return false;
  const sum = Array.from(value)
    .reverse()
    .reduce((s, c, i) => s + Number(c) * (i % 2 ? 3 : 1), 0);
  return sum > 0 && sum % 10 === 0;
}

export function macroScore(target: Nutrients, candidate: Food) {
  const a = macroEnergy(target),
    b = macroEnergy(candidate.nutrients);
  if (
    !a ||
    !b ||
    candidate.kcal <= 0 ||
    Math.abs(b - candidate.kcal) > Math.max(5, candidate.kcal * 0.2)
  )
    return Infinity;
  const delta =
    macros.reduce(
      (sum, id) => sum + Math.abs(target[id]! / a - candidate.nutrients[id]! / b) * (id === 'f' ? 9 : 4),
      0,
    ) / 2;
  const scaled = (b * (candidate.portion ?? candidate.basis)) / candidate.basis;
  return delta > 0.15 ? Infinity : delta + (0.05 * Math.abs(a - scaled)) / (a + scaled);
}
