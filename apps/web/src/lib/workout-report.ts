import { dayKey, shiftDay } from './nutrition';
import { completed, summary, type Movement, type Session } from './workout';

export function sessionDay(session: Session) {
  return session.localDate ?? dayKey(new Date(session.date));
}

export function exerciseHistory(history: Session[]) {
  const groups = new Map<string, (Movement & { date: string })[]>();
  for (const session of [...history].sort((a, b) =>
    sessionDay(a).localeCompare(sessionDay(b)) || Date.parse(a.date) - Date.parse(b.date))) {
    const merged = new Map<string, Movement>();
    for (const item of completed(session).movements) {
      const previous = merged.get(item.id);
      if (previous) previous.sets.push(...item.sets);
      else merged.set(item.id, item);
    }
    for (const item of merged.values()) {
      const rows = groups.get(item.id) ?? [];
      rows.push({ ...item, date: sessionDay(session) });
      groups.set(item.id, rows);
    }
  }
  return Array.from(groups.values()).sort((a, b) => b.at(-1)!.date.localeCompare(a.at(-1)!.date));
}

export type Point = { date: string; value: number | null };

export type Cardio = {
  id: string; date: string; activity: string; course: string;
  minutes?: number; distance?: number; rpe?: number; heartRate?: number;
  created: number; revision: string;
};

export function pace(row: Cardio) {
  if (!row.minutes || !row.distance) return '—';
  const seconds = Math.round(row.minutes * 60 / row.distance);
  return Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2,'0') + ' /km';
}

export function compareCardio(current: Cardio, rows: Cardio[]) {
  const key = (s: string) => s.trim().toLowerCase().replace(/\s+/g, ' ');
  const eligible = (r: Cardio) => !!(key(r.course) && r.minutes && r.distance && r.rpe);
  if (!eligible(current)) return null;
  const candidates = rows.filter(r => eligible(r) && r.date < current.date &&
    key(r.activity) === key(current.activity) && key(r.course) === key(current.course) &&
    Math.abs(r.rpe! - current.rpe!) <= 1).sort((a,b) => b.date.localeCompare(a.date));
  const timed = candidates.filter(r => Math.round(r.minutes! * 60) === Math.round(current.minutes! * 60));
  const matches = timed.length ? timed :
    candidates.filter(r => Math.round(r.distance! * 100) === Math.round(current.distance! * 100));
  const series = [current];
  for (const r of matches) {
    if (series.some(p => p.date === r.date || Math.abs(p.rpe! - r.rpe!) > 1)) continue;
    series.push(r);
    if (series.length === 6) break;
  }
  return { unit: timed.length ? 'km' : '분', series: series.reverse().map(r => ({
    date:r.date, value:timed.length ? r.distance! : r.minutes!,
  })) };
}

export function cardioWeeks(rows: Cardio[], end: string) {
  const monday = shiftDay(end, -((new Date(end+'T12:00:00').getDay()+6)%7));
  return Array.from({length:5}, (_,i) => {
    const date = shiftDay(monday,(i-4)*7);
    const until = shiftDay(date,7);
    const week = rows.filter(r => r.date >= date && r.date < until && r.date <= end);
    const timed = week.filter(r => r.minutes);
    const rated = timed.filter(r => r.rpe);
    return {
      date, count:week.length, timed:timed.length, rated:rated.length,
      minutes:timed.length ? timed.reduce((sum,r) => sum+r.minutes!,0) : null,
      load:rated.length ? rated.reduce((sum,r) => sum+r.minutes!*r.rpe!,0) : null,
    };
  });
}

// Web sessions contain completed sets only. Compare observed loads without
// inferring the target reps or that the athlete completed a prescribed plan.
export function performanceSeries(rows: (Movement & { date: string })[], range: number) {
  const sets = rows.at(-1)?.sets ?? [];
  const bodyweight = sets.every(s => Number(s.kg) === 0);
  const reps = Number(sets[0]?.reps);
  const consistent = sets.every(s => Number(s.reps) === reps);
  const points: Point[] = [];
  for (const row of rows.slice(-range).reverse()) {
    if (row.sets.length !== sets.length) break;
    const load = Number(row.sets[0].kg);
    if (bodyweight !== row.sets.every(s => Number(s.kg) === 0)) break;
    if (!bodyweight && consistent && row.sets.some(s => Number(s.reps) !== reps)) break;
    const value = bodyweight ? summary([row]).reps :
      consistent && load > 0 && row.sets.every(s => Number(s.kg) === load) ? load : null;
    points.unshift({ date: row.date, value });
    if (!consistent && !bodyweight) break;
  }
  const condition = bodyweight ? '총반복 수' : '기록 중량';
  return {
    points, unit: bodyweight ? '회' : 'kg',
    condition: condition + ' · ' + sets.length + '세트' +
      (!bodyweight && consistent ? ' · 세트당 ' + reps + '회 · 목표 미확인' : ''),
  };
}

export function weeklySeries(rows: (Movement & { date: string })[], end: string, range: number) {
  const monday = shiftDay(end, -((new Date(end + 'T12:00:00').getDay() + 6) % 7));
  const start = shiftDay(monday, -7 * (range - 1));
  const included = rows.filter(r => r.date >= start && r.date <= end);
  const weighted = included.some(r => r.sets.some(s => Number(s.kg) > 0));
  const mixed = weighted && included.some(r => r.sets.some(s => Number(s.kg) === 0));
  const points = Array.from({ length: range }, (_, i) => {
    const date = shiftDay(start, i * 7);
    const until = shiftDay(date, 7);
    const week = included.filter(r => r.date >= date && r.date < until);
    const { volume, count, reps } = summary(week);
    const days = new Set(week.map(r => r.date)).size;
    return { date, days, value: !count ? null : mixed ? count : weighted ? volume : reps };
  });
  return {
    points, unit: mixed ? '세트' : weighted ? 'kg·회' : '회',
    condition: mixed ? '근력 세트' : weighted ? '웨이트 훈련량' : '맨몸 반복',
  };
}
