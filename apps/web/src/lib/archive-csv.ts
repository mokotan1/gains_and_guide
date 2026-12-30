type Row = Record<string, unknown>;
type Archive = { browser?: Record<string, unknown[]>; account?: Record<string, unknown[]> };

const labels: Record<string, string> = {
  body: '신체 측정', activity: '하루 활동',
  history: '근력 운동', drafts: '운동 초안·계획', cardio: '유산소 운동',
  entries: '식사', days: '하루 활동', prefs: '섭취 목표', products: '등록 식품',
  bodies: '신체 측정', favorites: '즐겨찾기', legacy: '이전 운동 기록',
  workout: '근력 운동', food: '식사', goal: '섭취 목표', metrics: '일별 지표',
  timings: '세트 시간', breakfast: '아침', lunch: '점심', dinner: '저녁', snack: '간식',
};

function object(value: unknown): Row {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Row : {};
}

function cell(value: unknown) {
  const text = String(value ?? '').replace(/[\r\n]+/g, ' ');
  // Quoting alone does not prevent spreadsheet formula evaluation.
  const protect = /^[=+@\-＝＋＠－]/u.test(text.trimStart());
  return '"' + (protect ? "'" : '') + text.replaceAll('"', '""') + '"';
}

function workoutSummary(data: Row) {
  const movements = Array.isArray(data.movements) ? data.movements : [data];
  return movements.flatMap(raw => {
    const movement = object(raw);
    if (!Array.isArray(movement.sets)) return [];
    return movement.sets.map(value => {
      const set = object(value);
      return String(set.name ?? movement.name ?? '') + ' ' + (set.kg || set.kg === 0 ? set.kg + 'kg' : '—')
        + ' × ' + (set.reps ? set.reps + '회' : '—') + (set.done === false ? ' (미완료)' : '');
    });
  }).join(' / ');
}

function columns(source: string, table: string, value: unknown) {
  const row = object(value);
  const wrapped = table === 'records' || table === 'health';
  const kind = wrapped ? String(row.kind) : table;
  const data = wrapped ? object(row.data) : row;
  const food = object(data.food ?? data);
  const activity = kind === 'activity' ? data : object(data.activity ?? data.metrics);
  const settings = object(data.settings ?? data);
  const summary = workoutSummary(data);
  const name = summary || (kind === 'cardio' ? data.activity : food.name ?? data.course);
  return [
    source, labels[kind] ?? kind, row.localDate ?? row.date ?? row.local_date,
    row.id ?? row.set_id ?? row.key, row.version, name, labels[String(data.meal)] ?? data.meal,
    data.quantity, food.unit, food.kcal, food.basis, data.minutes, data.distance,
    data.rpe, data.heartRate, activity.steps, data.weight, data.muscle, data.height,
    settings.fixed, settings.deficit, data.rest_seconds, table,
  ];
}

export function archiveCsv(archive: Archive): string {
  const header = ['출처', '기록 종류', '날짜', '기록 ID', '버전', '이름·세트 상세', '끼니',
    '섭취량', '단위', '기준 열량(kcal)', '기준량', '시간(분)', '거리(km)', '체감 강도',
    '평균 심박(bpm)', '걸음 수', '체중·중량(kg)', '골격근량(kg)', '키(cm)',
    '고정 목표(kcal)', '열량 적자(kcal)', '휴식(초)', '원본 분류', '원본 JSON'];
  const lines: string[][] = [];
  for (const [key, label] of [['browser', '브라우저'], ['account', '계정']] as const) {
    const tables = key === 'browser'
      ? ['history','drafts','cardio','entries','days','prefs','products','bodies','favorites']
      : ['records','legacy','metrics','timings','health'];
    for (const table of tables) {
      const rows = archive[key]?.[table] ?? [];
      for (const value of rows) {
        const fields = columns(label, table, value);
        // One record per row. Keep large JSON below Excel's per-cell text limit.
        const json = JSON.stringify(value);
        const chunks = json.length <= 32000 ? [json] : json.match(/[\s\S]{1,15000}/gu) ?? [];
        while (header.length < fields.length + chunks.length)
          header.push('원본 JSON 이어짐 ' + (header.length - fields.length + 1));
        lines.push([...fields, ...chunks].map(cell));
      }
    }
  }
  const csv = lines.map(line => line.join(',') + ',""'.repeat(header.length - line.length));
  return '\uFEFF' + [header.map(cell).join(','), ...csv].join('\r\n') + '\r\n';
}
