import { useEffect, useState } from 'react';
import {
  CalendarDays,
  ChevronLeft,
  ChevronRight,
  CircleCheck,
  Coffee,
  Cookie,
  Flame,
  Footprints,
  MoonStar,
  Pencil,
  Plus,
  Salad,
  Sun,
  Trash2,
  Utensils,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { type DiaryData, explain, saveDay, saveEntry, storageError, useDiary } from '@/lib/diary';
import { useFeed, withAccountDiary, withAccountWorkouts } from '@/lib/records-sync';
import { useLog } from '@/lib/store';
import {
  type Entry,
  type Meal,
  type Nutrient,
  checkLabel,
  dayKey,
  energy,
  fmt,
  kcal,
  macros,
  mealIds,
  meals,
  nutrientIds,
  nutrientInfo,
  references,
  shiftDay,
  totals,
} from '@/lib/nutrition';
import { ActivitySheet, Sheet } from './forms';
import { FoodSheet } from './food-sheet';
import { Profile } from '../profile';
import './diary.css';

const mealIcons = { breakfast: Coffee, lunch: Sun, dinner: MoonStar, snack: Cookie };
type Summary = ReturnType<typeof totals>;
type Modal = 'activity' | { meal: Meal; entry?: Entry } | { remove: Entry };
const calories = (v?: number) => (v === undefined ? '—' : fmt(v, 0) + ' kcal');
function nutrient(total: Summary, id: Nutrient) {
  const val = total.grams[id];
  if (val === undefined) return '—';
  return (
    (total.missing.has(id) ? '최소 ' : total.estimated.has(id) ? '약 ' : '') +
    fmt(val, 2) +
    ' ' +
    nutrientInfo[id][1]
  );
}
function MacroLegend({ stats }: { stats: Summary }) {
  return (
    <div className="macro-legend">
      {macros.map((id, i) => (
        <div key={id}>
          <span>
            <i />
            {nutrientInfo[id][0]}
          </span>
          <strong>{nutrient(stats, id)}</strong>
          {stats.shares && <small>{stats.shares[i]}%</small>}
        </div>
      ))}
    </div>
  );
}
function SummaryPanel({
  data,
  stats,
  sets,
  show,
  now,
}: {
  data: DiaryData;
  stats: Summary;
  sets: number;
  show: (m: Modal) => void;
  now: Date;
}) {
  const { day, bodies, prefs, date } = data;
  const kg = day.activity.fastingWeight ?? bodies.find((b) => b.weight)?.weight;
  const budget = energy(bodies[0], prefs.settings, day.activity, sets, stats.calories, date, now, kg);
  const { target, left, protein, resting, projected, soFar, exercise, life } = budget;
  const percent = target ? Math.round((100 * stats.calories) / target) : 0;
  const partial = macros.some((id) => stats.missing.has(id));
  const hasFood = data.entries.some((e) => e.date === date);
  return (
    <>
      <section className="energy-banner">
        <div className="energy-lead">
          <div
            className="energy-ring"
            style={{ background: 'conic-gradient(#ffb483 ' + Math.min(100, percent) + '%,#ffffff25 0)' }}
          >
            <div>{target ? <b>{fmt(percent)}%</b> : <Utensils />}</div>
          </div>
          <div>
            <p>{left === undefined ? '섭취 열량' : left < 0 ? '초과 열량' : '남은 열량'}</p>
            <strong>
              {fmt(Math.abs(left ?? stats.calories))} <small>kcal</small>
            </strong>
            {target ? (
              <p>
                섭취 {fmt(stats.calories)} · 목표 {fmt(target)} kcal
              </p>
            ) : (
              <button
                onClick={() => {
                  window.location.hash = 'profile';
                }}
              >
                프로필에서 목표 설정 <ChevronRight size={15} />
              </button>
            )}
          </div>
        </div>
        <div className="banner-macros">
          <MacroLegend stats={stats} />
          {stats.shares ? (
            <div className="macro-line">
              {stats.shares.map((v, i) => (
                <i key={i} style={{ width: v + '%' }} />
              ))}
            </div>
          ) : null}
          {partial && <small>영양성분 일부 미제공 · 확인된 양 기준</small>}
          <p>
            {protein
              ? '단백질 목표 ' + fmt(protein) + 'g · 체중 ' + fmt(kg!) + 'kg 기준'
              : hasFood
                ? '체중을 입력하면 단백질 목표가 표시돼요.'
                : '식사를 추가하면 탄단지 비율이 표시돼요.'}
          </p>
        </div>
      </section>
      <aside className="diary-side">
        <section className="panel">
          <h2>
            <Flame />
            소모 열량
          </h2>
          <div className="nutrient-row">
            <span>기초대사량</span>
            <b>{calories(resting)}</b>
          </div>
          <div className="burn-values">
            {date === dayKey(now) && (
              <div>
                <span>지금까지</span>
                <b>{calories(soFar)}</b>
              </div>
            )}
            <div>
              <span>{date < dayKey(now) ? '하루 소모 추정' : '하루 예상'}</span>
              <b>{calories(projected)}</b>
            </div>
          </div>
          <div className="nutrient-row">
            <span>{day.activity.life === undefined ? '생활 활동 추정' : '생활 활동'}</span>
            <b>{calories(life)}</b>
          </div>
          <div className="nutrient-row">
            <span>{day.activity.exercise === undefined ? '운동 추정' : '운동'}</span>
            <b>{day.activity.exercise === undefined && (!kg || !sets) ? '—' : calories(exercise)}</b>
          </div>
          <div className="nutrient-row">
            <span>걸음 수</span>
            <b>{day.activity.steps === undefined ? '—' : fmt(day.activity.steps) + '보'}</b>
          </div>
          {day.activity.exercise === undefined && sets > 0 && (
            <p className="hint">
              저장된 운동 {sets}세트 · {kg ? '세트 수와 체중으로 추정' : '추정하려면 체중을 입력하세요.'}
            </p>
          )}
          {projected !== undefined && hasFood && (
            <p className="hint">
              {stats.calories === Math.round(projected)
                ? '하루 예상 소모와 섭취 열량이 같아요.'
                : `하루 예상 소모보다 ${calories(Math.abs(Math.round(projected) - stats.calories))} ${stats.calories > Math.round(projected) ? '더' : '덜'} 섭취`}
            </p>
          )}
          <Button className="mt-3 w-full" variant="outline" onClick={() => show('activity')}>
            <Footprints />
            하루 활동 기록
          </Button>
        </section>
        <section className="panel">
          <h2>
            <Salad />
            영양 상세
          </h2>
          {hasFood ? (
            <>
              {protein && (
                <div className="protein-meter">
                  <div className="nutrient-row">
                    <span>단백질</span>
                    <b>
                      {nutrient(stats, 'p')} / {fmt(protein)} g
                    </b>
                  </div>
                  <progress aria-label="단백질 목표" max={protein} value={stats.grams.p ?? 0} />
                </div>
              )}
              {Math.round(stats.high) !== Math.round(stats.low) && (
                <p className="hint">
                  열량 추정 범위 {fmt(stats.low, 0)}~{calories(stats.high)}
                </p>
              )}
              <details>
                <summary>비타민·무기질 등 {nutrientIds.length}종</summary>
                <p className="hint mt-3">
                  앱의 비교 기준은 2025 한국인 영양소 섭취기준 중 남성 19~29세 값이에요. 개인별 목표와
                  다를 수 있어요.
                </p>
                {nutrientIds.map((id) => {
                  const pair = stats.bounds[id];
                  const reference = references[id];
                  return (
                    <div key={id} className="nutrient-row">
                      <span>
                        {nutrientInfo[id][0]}
                        {reference && (
                          <small>
                            {reference[1]} {fmt(reference[0])}{' '}
                            {id === 'b3' ? 'mg NE' : nutrientInfo[id][1]}
                          </small>
                        )}
                      </span>
                      <b>
                        {nutrient(stats, id)}
                        {pair && pair[1] > pair[0] && (
                          <small>
                            {fmt(pair[0])}~{fmt(pair[1])} {nutrientInfo[id][1]}
                          </small>
                        )}
                      </b>
                    </div>
                  );
                })}
                <p className="hint">
                  ‘약’은 추정값 포함, ‘최소’는 일부 식품의 정보가 빠진 합계예요. — 는 미제공 항목이에요.
                  니아신은 mg과 mg NE의 근사 비교예요.
                </p>
              </details>
            </>
          ) : (
            <p className="hint mt-4">기록한 음식의 단백질과 미량 영양소를 확인할 수 있어요.</p>
          )}
        </section>
      </aside>
    </>
  );
}

function MealSplit({ entries }: { entries: Entry[] }) {
  const amounts = mealIds.map((id) =>
    entries.filter((e) => e.meal === id).reduce((s, e) => s + kcal(e), 0),
  );
  const sum = amounts.reduce((s, k) => s + k, 0);
  if (amounts.filter((k) => k > 0).length < 2) return null;
  return (
    <div className="meal-split" role="group" aria-label="끼니별 열량 비중">
      <div aria-hidden="true">
        {amounts.map((k, i) => (
          <i key={i} style={{ width: (k / sum) * 100 + '%' }} />
        ))}
      </div>
      {mealIds.map((id, i) =>
        amounts[i] > 0 ? (
          <span key={id}>
            {meals[id]} {fmt((amounts[i] / sum) * 100)}%
          </span>
        ) : null,
      )}
    </div>
  );
}

function Week({ data, jump }: { data: DiaryData; jump: (s: string) => void }) {
  const days = Array.from({ length: 7 }, (_, i) => {
    const date = shiftDay(data.date, i - 6);
    const entries = data.entries.filter((it) => it.date === date);
    return {
      date,
      k: entries.length ? totals(entries).calories : undefined,
      complete: data.days.find((d) => d.date === date)?.complete,
    };
  });
  const complete = days.filter((x) => x.complete && x.k !== undefined);
  const max = Math.max(1, ...days.map((x) => x.k ?? 0));
  return (
    <section className="panel week">
      <h2>
        <CalendarDays />
        최근 7일 섭취량
      </h2>
      <div className="week-bars">
        {days.map(({ date, k, complete }) => (
          <button
            key={date}
            className={date === data.date ? 'current' : ''}
            onClick={() => jump(date)}
            aria-label={date + ' ' + (k === undefined ? '미기록' : calories(k))}
          >
            <b>{k === undefined ? '—' : fmt(k)}</b>
            <span style={{ height: Math.max(3, ((k ?? 0) * 70) / max) }} />
            <small>
              {date.slice(5).replace('-', '.')}
              {complete ? ' ✓' : ''}
            </small>
          </button>
        ))}
      </div>
      <p className="hint">
        {complete.length
          ? '기록 완료 ' +
            complete.length +
            '일 평균 ' +
            calories(complete.reduce((s, d) => s + d.k!, 0) / complete.length)
          : '기록 완료한 날만 평균에 포함해요. — 는 미기록 날짜예요.'}
      </p>
    </section>
  );
}

function DayView({ data, now, jump }: { data: DiaryData; now: Date; jump: (s: string) => void }) {
  const [modal, show] = useState<Modal>();
  const [busy, saving] = useState(false);
  const [error, report] = useState('');
  const history = withAccountWorkouts(useLog((s) => s.history), useFeed(s => s.rows));
  const entries = data.entries.filter((item) => item.date === data.date);
  const stats = totals(entries);
  const sets = history
    .filter((s) => (s.localDate ?? dayKey(new Date(s.date))) === data.date)
    .reduce((sum, s) => sum + s.movements.reduce((count, m) => count + m.sets.length, 0), 0);
  function close() {
    show(undefined);
    report('');
  }
  async function change(action: () => Promise<void>) {
    if (busy) return;
    saving(true);
    try {
      await action();
      close();
    } catch (e) {
      report(explain(e));
    } finally {
      saving(false);
    }
  }
  function add() {
    const hour = now.getHours();
    show({ meal: hour < 11 ? 'breakfast' : hour < 15 ? 'lunch' : hour < 17 ? 'snack' : 'dinner' });
  }
  return (
    <>
      <div className="diary-title">
        <h1>식단 기록</h1>
        <DayPicker date={data.date} now={now} jump={jump} label="식단 날짜" />
        <Button onClick={add} variant="accent">
          <Plus />
          식사 추가
        </Button>
      </div>
      <div className="diary-grid">
        <SummaryPanel data={data} now={now} stats={stats} sets={sets} show={show} />
        <div className="diary-ledger">
          <section className="panel meals">
            <div className="ledger-heading">
              <h2>
                <Utensils />
                식사 내역
              </h2>
              <b>{entries.length ? fmt(stats.calories) + ' kcal' : '아직 기록이 없어요'}</b>
            </div>
            <MealSplit entries={entries} />
            {mealIds.map((id) => {
              const Icon = mealIcons[id];
              const group = entries.filter((e) => e.meal === id);
              const sums = totals(group);
              return (
                <div key={id} className="meal-block">
                  <div className="meal-heading">
                    <span className={'meal-icon ' + id}>
                      <Icon size={21} />
                    </span>
                    <h3>{meals[id]}</h3>
                    <strong>{group.length ? calories(sums.calories) : '—'}</strong>
                    <button
                      aria-label={meals[id] + ' 추가'}
                      className="meal-plus"
                      onClick={() => show({ meal: id })}
                    >
                      <Plus size={19} />
                    </button>
                  </div>
                  {!!group.length && (
                    <>
                      <p className="meal-macros">
                        {macros
                          .map((key) => nutrientInfo[key][0] + ' ' + nutrient(sums, key))
                          .join(' · ')}
                      </p>
                      {group.map((entry) => (
                        <div className="food-line" key={entry.id}>
                          <button className="line-name" disabled={entry.version < 0} onClick={() => show({ meal: id, entry })}>
                            <b>{entry.food.name}</b>
                            <small>
                              {fmt(entry.quantity, 3)} {entry.food.unit} · {entry.food.source}
                            </small>
                            {checkLabel(entry.food) && (
                              <small className="flag">표시 열량과 탄단지 확인 필요</small>
                            )}
                          </button>
                          <strong>{calories(kcal(entry))}</strong>
                          {entry.version < 0 ? <small>계정 기록</small> : <>
                          <button
                            aria-label={entry.food.name + ' 수정'}
                            onClick={() => show({ meal: id, entry })}
                          >
                            <Pencil size={17} />
                          </button>
                          <button
                            aria-label={entry.food.name + ' 삭제'}
                            onClick={() => show({ remove: entry })}
                          >
                            <Trash2 size={17} />
                          </button></>}
                        </div>
                      ))}
                    </>
                  )}
                </div>
              );
            })}
            {entries.length > 0 && (
              <div className="ledger-foot">
                <button
                  className="link-button"
                  aria-pressed={!!data.day.complete}
                  disabled={busy}
                  onClick={() => change(() => saveDay({ ...data.day, complete: !data.day.complete }))}
                >
                  <CircleCheck size={20} />
                  {data.day.complete ? '기록 완료됨 · 취소' : '하루 식단 기록 완료'}
                </button>
                <small>음식을 바꾸면 완료가 해제돼요.</small>
              </div>
            )}
            {error && !modal && <p role="alert">{error}</p>}
          </section>
          <Week data={data} jump={jump} />
        </div>
      </div>
      {modal === 'activity' && <ActivitySheet data={data} close={close} />}
      {typeof modal === 'object' &&
        ('remove' in modal ? (
          <Sheet title="식사 기록 삭제" close={close}>
            <div className="diary-form">
              <p>{modal.remove.food.name} 기록을 삭제할까요?</p>
              {error && <p role="alert">{error}</p>}
              <div className="form-actions">
                <Button variant="outline" onClick={close}>
                  취소
                </Button>
                <Button disabled={busy} onClick={() => change(() => saveEntry(modal.remove, true))}>
                  삭제
                </Button>
              </div>
            </div>
          </Sheet>
        ) : (
          <FoodSheet data={data} initial={modal} close={close} />
        ))}
    </>
  );
}

function DayPicker({
  date,
  now,
  jump,
  label,
}: {
  date: string;
  now: Date;
  jump: (s: string) => void;
  label: string;
}) {
  return (
    <div className="day-nav">
      <button
        aria-label="이전 날짜"
        disabled={date <= '1900-01-01'}
        onClick={() => jump(shiftDay(date, -1))}
      >
        <ChevronLeft />
      </button>
      <label>
        <CalendarDays size={17} />
        {date.replaceAll('-', '. ')}
        <input
          type="date"
          aria-label={label}
          value={date}
          min="1900-01-01"
          max="2200-12-31"
          onChange={(e) => {
            if (e.target.value && e.target.validity.valid) jump(e.target.value);
          }}
        />
      </label>
      <button
        aria-label="다음 날짜"
        disabled={date >= '2200-12-31'}
        onClick={() => jump(shiftDay(date, 1))}
      >
        <ChevronRight />
      </button>
      <button className="today" disabled={date === dayKey(now)} onClick={() => jump(dayKey())}>
        오늘
      </button>
    </div>
  );
}
export function NutritionDiary({
  profile,
  selected,
  select,
}: {
  profile: boolean;
  selected?: string;
  select: (s?: string) => void;
}) {
  const [now, tick] = useState(() => new Date());
  const date = selected ?? dayKey(now);
  const { data, failed } = useDiary(date);
  const { uid, rows } = useFeed();
  const jump = (s: string) => select(s === dayKey() ? undefined : s);
  useEffect(() => {
    const timer = setInterval(() => tick(new Date()), 30000);
    return () => clearInterval(timer);
  }, []);
  return (
    <div className="diary">
      {failed ? (
        <p role="alert">{storageError}</p>
      ) : !data ? (
        <p role="status">식단을 불러오는 중…</p>
      ) : profile ? (
        <Profile
          key={date}
          data={data}
          now={now}
          picker={<DayPicker date={date} now={now} jump={jump} label="프로필 날짜" />}
        />
      ) : (
        <DayView key={date + (uid ?? '')} data={withAccountDiary(data, rows)} now={now} jump={jump} />
      )}
    </div>
  );
}
