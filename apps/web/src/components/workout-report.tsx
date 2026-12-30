'use client';

import { useMemo, useState, type ReactNode } from 'react';
import { CalendarDays, ChevronLeft, ChevronRight, Footprints, RefreshCw } from 'lucide-react';
import { ActivitySheet } from './nutrition/forms';
import { Button } from './ui/button';
import { CardioReport } from './cardio-report';
import { useDiary } from '@/lib/diary';
import { dayKey, energy, fmt, shiftDay, totals } from '@/lib/nutrition';
import { refreshRecords, useFeed, withAccountDiary } from '@/lib/records-sync';
import { summary, type Session } from '@/lib/workout';
import { exerciseHistory, performanceSeries, sessionDay, weeklySeries, type Point } from '@/lib/workout-report';

const modes = ['루틴 성장', '심폐 지구력', '소모 열량'];
const number = (n: number) => fmt(n, 3);
const signed = (n: number) => (n > 0 ? '+' : '') + number(n);
const shortDate = (date: string) => date.slice(5).replace('-', '/');
const grid = 'grid gap-4 md:grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)]';
const note = 'text-sm leading-relaxed text-muted';
const selectStyle = 'min-h-11 max-w-full rounded-xl border border-line bg-white px-3 font-semibold text-primary';

function Trend({ points, unit, bars }: { points: Point[]; unit: string; bars: boolean }) {
  const values = points.flatMap(p => p.value === null ? [] : [p.value]);
  if (!values.length) return null;
  const base = bars ? 0 : Math.min(...values);
  const scale = Math.max(...values) - base;
  const x = (i: number) => 300 * (i + 0.5) / points.length;
  const y = (n: number) => scale ? 100 - (n - base) * 85 / scale : 55;
  return <div className="my-4" aria-hidden="true">
    <svg viewBox="0 0 300 115" className="h-40 w-full" preserveAspectRatio="none">
      {[15, 57.5, 100].map(h => <path key={h} d={'M0 ' + h + ' H300'} stroke="#dce4df"/>)}
      {points.map(({value}, i) => {
        if (value === null) return null;
        const previous = points[i - 1]?.value;
        return <g key={i} fill="#126354">
          <title>{points[i].date} {number(value)}{unit}</title>
          {bars ? <rect x={x(i)-11} y={y(value)} width="22" height={100-y(value)} rx="3"/> :
            <>
              {previous != null && <line x1={x(i-1)} y1={y(previous)} x2={x(i)} y2={y(value)} stroke="#126354" strokeWidth="2"/>}
              <circle cx={x(i)} cy={y(value)} r="3.5" stroke="white" strokeWidth="1.3"/>
            </>}
        </g>;
      })}
    </svg>
    <div className="flex text-center text-xs tabular-nums text-muted">
      {points.map((p,i) => <span className="flex-1" key={i}>{shortDate(p.date)}</span>)}
    </div>
  </div>;
}

function Strength({ history }: { history: Session[] }) {
  const [mode, setMode] = useState(0);
  const [range, setRange] = useState(4);
  const [exercise, choose] = useState('');
  const groups = useMemo(() => exerciseHistory(history), [history]);
  const rows = groups.find(g => g[0].id === exercise) ?? groups[0];
  if (!rows) return <section className="panel grid gap-2">
    <h2>루틴 성장</h2>
    <p className={note}>근력 운동을 저장하면 종목별 성장과 훈련량을 확인할 수 있어요. 유산소 기록은 심폐 지구력에서 확인하세요.</p>
  </section>;
  const latest = rows.at(-1)!;
  const volume = mode === 1;
  const weeks = weeklySeries(rows, dayKey(), range);
  const { points, unit, condition } = volume ? weeks : performanceSeries(rows, range);
  const value = volume && points.some(p => p.value !== null)
    ? points.reduce((sum, p) => sum + (p.value ?? 0), 0) : points.at(-1)?.value;
  const previous = points.at(-2)?.value;
  const delta = !volume && value != null && previous != null ? value - previous : null;
  return <>
    <div className="flex flex-wrap items-center justify-between gap-3">
      <div className="flex w-full gap-1 rounded-xl bg-white p-1 md:w-72">
        {['성장', '훈련량', '수행률'].map((item,i) =>
          <button className="preset min-h-10" key={item} aria-pressed={mode === i} onClick={() => setMode(i)}>{item}</button>)}
      </div>
      <div className="flex min-w-0 max-w-full flex-wrap gap-2">
        <select aria-label="종목 선택" className={selectStyle} value={latest.id} onChange={e => choose(e.target.value)}>
          {groups.map(g => <option key={g[0].id} value={g[0].id}>{g.at(-1)!.name}</option>)}
        </select>
        {mode !== 2 && <select className={selectStyle} aria-label="비교 기간" value={range} onChange={e => setRange(Number(e.target.value))}>
          {[2,3,4,6].map(n => <option key={n} value={n}>최근 {n}{volume ? '주' : '회'}</option>)}
        </select>}
      </div>
    </div>
    {mode === 2 ? <section className="panel grid gap-2">
      <h2>계획 정보 없음</h2>
      <p className={note}>저장된 기록에는 목표 세트와 반복 수가 없어 수행률을 계산할 수 없어요.</p>
    </section> : <div className={grid}>
      <section className="panel min-w-0">
        <h2 className="wrap-anywhere">{latest.name}</h2>
        <div className="my-2 flex flex-wrap items-center gap-3">
          <strong className="text-3xl text-primary">{value == null ? volume ? '기록 대기' : '비교 대기' : number(value) + ' ' + unit}</strong>
          {delta !== null && <span className="rounded-full bg-mint px-3 py-1 text-sm font-bold text-primary">{delta === 0 ? '유지' : signed(delta) + unit}</span>}
        </div>
        <p className={note}>{condition}{volume && ' · 최근 ' + range + '주'}</p>
        <Trend points={points} unit={unit} bars={volume}/>
        <p className={note}>{volume ? '불러온 운동량을 월요일부터 주별로 합산했어요. 기록이 없는 주는 비워 두었어요.' :
          value == null ? '같은 중량과 반복 수로 수행한 기록이 필요해요.' :
          previous == null ? '같은 조건의 기록이 한 번 더 필요해요.' : '같은 종목과 조건의 직전 기록을 기준으로 표시해요.'}</p>
      </section>
      <section className="panel min-w-0">
        <h2>{volume ? '주간 기록' : '회차별 기록'}</h2>
        <table className="mt-3 w-full text-right text-sm tabular-nums">
          <thead className="text-muted"><tr><th className="py-2 text-left">{volume ? '시작일' : '날짜'}</th>
            <th>{volume ? '참여 일수' : '기록'}</th><th>{volume ? unit : '변화'}</th></tr></thead>
          <tbody>{points.map((p,i) => {
            const prior = points[i-1]?.value;
            return <tr key={i} className="border-t border-line">
              <td className="py-3 text-left">{shortDate(p.date)}</td>
              <td>{p.value == null ? '—' : volume ? weeks.points[i].days + '일' : number(p.value) + unit}</td>
              <td>{p.value == null ? '—' : volume ? number(p.value) : prior == null ? '—' : signed(p.value - prior) + unit}</td>
            </tr>;
          }).reverse()}</tbody>
        </table>
      </section>
    </div>}
    {!volume && <section className="panel grid gap-2">
      <h2>최근 실제 수행</h2>
      <p className={note}>{latest.date} · {latest.name}</p>
      <div className="flex flex-wrap gap-2">{latest.sets.map((s,i) =>
        <span className="rounded-lg bg-mint px-3 py-2 text-sm font-semibold text-primary" key={s.key}>
          {i + 1}세트 · {Number(s.kg) > 0 && number(Number(s.kg)) + ' kg × '}{s.reps}회
        </span>)}</div>
    </section>}
  </>;
}

function Calories({ history, date }: { history: Session[]; date: string }) {
  const rows = useFeed(s => s.rows);
  const [editing, edit] = useState(false);
  const { data, failed } = useDiary(date);
  if (failed) return <p role="alert">식단 기록을 불러오지 못했어요.</p>;
  if (!data) return <p role="status">식단 기록을 불러오는 중…</p>;
  const { day, entries, bodies, prefs } = withAccountDiary(data, rows);
  const food = entries.filter(e => e.date === date);
  const intake = totals(food).calories;
  const weight = day.activity.fastingWeight ?? bodies.find(b => b.weight)?.weight;
  const sets = summary(history.filter(s => sessionDay(s) === date).flatMap(s => s.movements)).count;
  const budget = energy(bodies[0], prefs.settings, day.activity, sets, intake, date, new Date(), weight);
  const kcal = (n?: number) => n == null ? '—' : fmt(n, 0) + ' kcal';
  const exercise = day.activity.exercise ?? (sets && weight ? budget.strength : undefined);
  const steps = day.activity.steps;
  const remaining = steps == null ? undefined : 10000 - steps;
  return <div className={grid}>
    <section className="panel grid content-start gap-3">
      <h2>하루 예상 소모 열량</h2>
      <strong className="text-3xl text-primary">{kcal(budget.projected)}</strong>
      <p className={note}>{budget.resting == null ? '프로필에서 신체 정보를 입력하면 예상 소모 열량을 볼 수 있어요.' :
        '기초대사량과 생활 활동, 운동 소모 열량을 합한 추정치예요.'}</p>
      <dl className="grid gap-2">
        <div><dt>현재까지 소모</dt><dd>{kcal(budget.soFar)}</dd></div>
        <div><dt>섭취 열량</dt><dd>{kcal(food.length ? intake : undefined)}</dd></div>
        <div><dt>하루 섭취 목표</dt><dd>{kcal(budget.target)}</dd></div>
      </dl>
      {budget.resting == null && <a className="font-semibold text-primary underline underline-offset-4" href="#profile">프로필에서 기초대사량 계산</a>}
    </section>
    <section className="panel grid content-start gap-3 md:order-last md:col-span-2">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2><Footprints/>하루 걸음</h2>
        <Button variant="outline" onClick={() => edit(true)}>하루 활동 기록</Button>
      </div>
      <p><strong className="text-2xl text-primary">{steps == null ? '미기록' : number(steps) + '보'}</strong>
        <span className="ml-2 text-muted">목표 10,000보</span></p>
      {steps != null && <progress aria-label="걸음 목표 달성률" className="w-full accent-primary" max={10000} value={Math.min(10000, steps)}/>}
      <p className={note}>{remaining == null ? '오늘의 걸음 수 기록이 아직 없어요.' :
        remaining > 0 ? '목표까지 ' + number(remaining) + '보' :
          remaining === 0 ? '목표를 달성했어요.' : '목표보다 ' + number(-remaining) + '보 더 걸음'}</p>
    </section>
    {editing && <ActivitySheet data={data} close={() => edit(false)}/>}
    <section className="panel grid content-start gap-3">
      <h2>소모 열량 구성</h2>
      <dl className="grid gap-2">
        <div><dt>기초대사량</dt><dd>{kcal(budget.resting)}</dd></div>
        <div><dt>생활 활동</dt><dd>{kcal(budget.life)}</dd></div>
        <div><dt>운동 소모</dt><dd>{kcal(exercise)}</dd></div>
      </dl>
      <p className={note}>{day.activity.exercise != null ? '직접 입력한 운동 소모 열량을 반영했어요.' :
        exercise != null ? '체중과 완료한 근력 운동 ' + sets + '세트로 추정했어요.' :
        '운동 소모 열량을 직접 입력하거나 체중과 근력 운동을 기록하세요.'}</p>
    </section>
  </div>;
}

type ReportProps = {
  history: Session[]; children: ReactNode; date?: string; onDateChange?: (date: string) => void;
};

export function WorkoutReport({ history, children, date, onDateChange }: ReportProps) {
  const [mode, select] = useState(0);
  const [localDate, setDate] = useState(() => dayKey());
  const revision = useFeed(s => s.revision);
  const selected = onDateChange ? date || dayKey() : localDate;
  const change = onDateChange ?? setDate;
  return <div className="diary grid min-w-0 grid-cols-1 gap-4">
    <header className="rounded-2xl bg-[#142d30] p-3 text-white sm:p-5">
      <div className="mb-3 flex items-center justify-between pl-2">
        <h1 className="m-0! text-xl!">운동 리포트</h1>
        <button title="기록 새로고침" aria-label="기록 새로고침" className="rounded-full p-3 hover:bg-white/10" onClick={refreshRecords}>
          <RefreshCw key={revision} size={19} className={revision ? 'motion-safe:animate-[spin_0.6s_1]' : ''}/>
        </button>
      </div>
      <div className="grid grid-cols-3 gap-1.5 sm:gap-3">
        {modes.map((item,i) => <button key={item} aria-pressed={mode === i} onClick={() => select(i)}
          className="min-h-12 rounded-xl bg-[#244447] py-2 text-[15px] font-bold aria-pressed:bg-accent aria-pressed:text-[#142d30]">
          {item}
        </button>)}
      </div>
    </header>
    <div className="grid min-w-0 grid-cols-1 gap-4" hidden={mode !== 0}>
      <Strength history={history}/>
    </div>
    {mode === 1 && <CardioReport key={revision}/>}
    {mode === 2 && <>
      <div className="day-nav justify-self-center">
        <button aria-label="이전 날짜" disabled={selected <= '1900-01-01'} onClick={() => change(shiftDay(selected,-1))}><ChevronLeft/></button>
        <label>
          <CalendarDays size={17}/>{selected.replaceAll('-', '. ')}
          <input type="date" aria-label="소모 열량 날짜" min="1900-01-01" max="2200-12-31" value={selected}
            onChange={e => { if (e.target.value && e.target.validity.valid) change(e.target.value); }}/>
        </label>
        <button aria-label="다음 날짜" disabled={selected >= '2200-12-31'} onClick={() => change(shiftDay(selected,1))}><ChevronRight/></button>
        <button className="today" disabled={selected === dayKey()} onClick={() => change(dayKey())}>오늘</button>
      </div>
      <Calories key={revision + ':' + selected} history={history} date={selected}/>
    </>}
    <h2 className="mt-3">운동 기록</h2>
    {children}
  </div>;
}
