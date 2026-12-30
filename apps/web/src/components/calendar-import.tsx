import { useEffect, useRef, useState } from 'react';
import { CalendarDays, ChevronRight, Plus, X } from 'lucide-react';
import { bounds, calendars, events, parseExercises, readIcs, sessionId, type Calendar, type CalendarEvent } from '@/lib/calendar';
import { dayKey, shiftDay } from '@/lib/nutrition';
import { prepareGoogle, requestCalendarAccess } from '@/lib/google-calendar';
import { calendarPlans, saveCalendarSession, startCalendarPlan, useLog } from '@/lib/store';
import { movement, newSet, search, validSet, type Exercise, type Movement, type Session } from '@/lib/workout';
import { localRecordsMode, previewMode } from '@/lib/records-target';
import { Button } from './ui/button';
import { Sheet } from './nutrition/forms';

const online = !localRecordsMode && !previewMode;

export function CalendarImport() {
  const owner = useLog(s => s.owner);
  const [open, show] = useState(false);
  const [plans, update] = useState<Session[]>([]);
  const [message, report] = useState('');
  useEffect(() => {
    let active = true;
    calendarPlans().then(rows => { if (active) update(rows); }).catch(() => {
      if (active) report('브라우저에 저장한 계획을 읽지 못했어요.');
    });
    return () => { active = false; };
  }, [open]);
  return <section className="panel grid gap-3 min-w-0">
    <h2><CalendarDays />구글 캘린더</h2>
    <p className="text-sm text-muted">일정을 골라 운동 계획이나 완료 기록으로 가져오세요. 원본 일정은 변경되지 않아요.</p>
    <Button variant="outline" onClick={() => { report(''); show(true); }}>일정 가져오기 <ChevronRight /></Button>
    {message && <p role="status" className="text-sm text-primary">{message}</p>}
    {plans.map(plan => <div key={plan.id} className="grid gap-2 border-t border-line pt-3">
      <b>{plan.localDate} 운동 계획</b>
      <span className="text-sm text-muted">{plan.movements.map(m => m.name + ' ' + m.sets.length + '세트').join(' · ')}</span>
      <Button onClick={async () => {
        try { await startCalendarPlan(plan.id, owner); window.location.hash = 'workout'; }
        catch (e) { report(e instanceof Error && e.message.includes('운동을') ? e.message : '다른 탭의 기록을 확인하고 새로고침하세요.'); }
      }}>오늘 운동으로 시작</Button>
    </div>)}
    {open && <CalendarSheet close={(result) => { show(false); report(result ?? ''); }} />}
  </section>;
}

function CalendarSheet({close}:{close:(result?:string)=>void}) {
  const owner = useLog(s => s.owner);
  const [ready, setReady] = useState(false);
  const [catalog,setCatalog] = useState<Exercise[]>([]);
  const [choices,setChoices] = useState<Calendar[]>([]);
  const [selected,pick] = useState('');
  const [from,setFrom] = useState(() => dayKey());
  const [to,setTo] = useState(() => shiftDay(from,7));
  const [rows,setRows] = useState<CalendarEvent[]>([]);
  const [event,select] = useState<CalendarEvent>();
  const [items,edit] = useState<Movement[]>([]);
  const [query,find] = useState('');
  const [message,report] = useState('');
  const [busy,block] = useState(false);
  const [finished,mark] = useState(false);
  const token = useRef('');
  const controller = useRef<AbortController | null>(null);

  useEffect(() => {
    const abort = new AbortController();
    controller.current = abort;
    if (online) prepareGoogle().then(() => setReady(true)).catch(() => report('Google을 불러오지 못했어요. 파일로도 가져올 수 있어요.'));
    fetch('/generated/exercises.json',{signal:abort.signal}).then(r => r.json()).then(setCatalog)
      .catch(() => { if (!abort.signal.aborted) report('운동 목록을 불러오지 못했어요. 다시 열어주세요.'); });
    return () => { abort.abort(); token.current = ''; };
  },[]);

  function reset() { setRows([]); report(''); }
  async function run(action:(signal:AbortSignal)=>Promise<void>) {
    if (busy || !controller.current) return;
    block(true); report('');
    try { await action(controller.current.signal); }
    catch (e) {
      report(e instanceof Error && e.name === 'Error' && /[가-힣]/.test(e.message) ? e.message : '처리하지 못했어요. 연결과 브라우저 저장 공간을 확인하세요.');
    } finally { block(false); }
  }
  function display(results:CalendarEvent[], skipped=0) {
    setRows(results);
    report((results.length ? results.length+'개 일정 중 가져올 일정을 선택하세요.' : '이 기간에 가져올 일정이 없어요.') +
      (skipped ? ' 반복 일정이나 지원하지 않는 시간대 등 '+skipped+'건은 제외했어요.' : ''));
  }
  const replace = (item:Movement) => edit(items.map(m => item.key===m.key ? item : m));
  const valid = items.length > 0 && items.every(m => m.sets.length && m.sets.every(validSet));
  return <Sheet title="캘린더 운동 가져오기" close={() => close()}>
    <fieldset disabled={busy} className="diary-form">
      {!event ? <>
        <p className="text-sm text-muted">선택한 기간의 일정을 이 브라우저에서만 읽어요. 창을 닫으면 연결이 종료됩니다.</p>
        {online && (!choices.length ?
          <Button disabled={!ready} onClick={() => run(async signal => {
            reset();
            const access = await requestCalendarAccess();
            if (signal.aborted) return;
            const options = await calendars(access,signal);
            if (signal.aborted) return;
            if (!options.length) throw Error('읽을 수 있는 캘린더가 없어요.');
            token.current = access;
            setChoices(options); pick((options.find(c=>c.primary) ?? options[0]).id);
          })}>Google 캘린더 연결</Button> :
          <div className="grid gap-2">
            <label className="diary-field">캘린더<select value={selected} onChange={e=>{pick(e.target.value);reset();}}>
              {choices.map(c=><option key={c.id} value={c.id}>{c.summary}</option>)}
            </select></label>
            <Button variant="ghost" onClick={()=>{token.current='';setChoices([]);reset();}}>연결 종료</Button>
          </div>)}
        <div className="grid gap-2 sm:grid-cols-2">
          <label className="diary-field">시작일<span><input type="date" value={from} onChange={e=>{setFrom(e.target.value);reset();}}/></span></label>
          <label className="diary-field">종료일<span><input type="date" value={to} onChange={e=>{setTo(e.target.value);reset();}}/></span></label>
        </div>
        {!!choices.length && <Button onClick={()=>run(async signal=>{
          reset(); display(await events(token.current,selected,from,to,signal));
        })}>일정 조회</Button>}
        <label className="diary-field">캘린더 파일로 가져오기 (.ics)
          <input type="file" accept=".ics,text/calendar" className="text-sm file:mr-2 file:rounded-lg file:bg-mint file:px-3 file:py-2" onChange={e=>{
            const file = e.target.files?.[0]; e.target.value='';
            if (file) void run(async ()=>{
              reset(); bounds(from,to);
              if (file.size > 5*1024*1024) throw Error('5MB 이하의 파일을 선택하세요.');
              const result = readIcs(await file.text(),from,to);
              display(result.rows,result.skipped);
            });
          }}/>
          <small>최대 93일 · 500개 일정 · 반복 일정은 Google 연결로 조회하세요.</small>
        </label>
        {rows.map((row,i)=><button key={i} disabled={!catalog.length} className="rounded-xl border border-line p-3 text-left hover:bg-mint" onClick={()=>{
          select(row); edit(parseExercises(row,catalog)); mark(false); find(''); report('');
        }}><span className="block text-sm text-muted">{row.date}</span><b className="break-all">{row.title}</b></button>)}
      </> : <>
        <Button variant="ghost" onClick={()=>{select(undefined);report('');}}>일정 목록으로</Button>
        <strong className="break-all">{event.date} · {event.title}</strong>
        {event.notes && <p className="max-h-32 overflow-auto whitespace-pre-wrap break-all text-sm text-muted">{event.notes}</p>}
        <p className="text-sm">가져올 운동과 세트별 수치를 확인하세요. 맨몸 운동은 0kg으로 입력하세요.</p>
        {items.map(m=><div key={m.key} className="grid gap-2 rounded-xl border border-line p-3">
          <div className="flex items-center justify-between"><b>{m.name}</b>
            <Button variant="ghost" size="icon" aria-label={m.name+' 제외'} onClick={()=>edit(items.filter(item=>item.key!==m.key))}><X/></Button></div>
          {m.sets.map((s,i)=><div className="flex items-center gap-2" key={s.key}>
            {(['kg','reps'] as const).map(k=><label key={k} className="diary-field flex-1"><span>
              <input aria-label={m.name+' '+(i+1)+'세트 '+(k==='kg'?'중량':'횟수')} value={s[k]} inputMode={k==='kg'?'decimal':'numeric'}
                onChange={e=>replace({...m,sets:m.sets.map(a=>a===s?{...a,[k]:e.target.value}:a)})}/>{k==='kg'?'kg':'회'}
            </span></label>)}
            <Button variant="ghost" size="icon" disabled={m.sets.length===1} aria-label={(i+1)+'세트 삭제'} onClick={()=>replace({...m,sets:m.sets.filter(a=>a!==s)})}><X/></Button>
          </div>)}
          <Button variant="outline" disabled={m.sets.length>=30} onClick={()=>replace({...m,sets:[...m.sets,newSet()]})}><Plus/>세트 추가</Button>
        </div>)}
        <label className="diary-field">운동 추가<span><input placeholder="운동 이름 검색" value={query} onChange={e=>find(e.target.value)}/></span></label>
        {query.trim() && search(catalog,query).slice(0,8).map(x=><Button key={x.id} variant="outline" onClick={()=>{edit([...items,movement(x)]);find('');}}>{x.name}</Button>)}
        {event.date<=dayKey() ? <label className="flex items-center gap-2"><input type="checkbox" checked={finished} onChange={e=>mark(e.target.checked)}/>실제로 수행한 세트입니다. 완료 기록으로 저장합니다.</label>
          : <p>미래 일정은 운동 계획으로 저장합니다.</p>}
        {!valid && <p className="text-sm text-muted">운동을 선택하고 모든 세트의 중량과 횟수를 입력하세요.</p>}
        <Button disabled={!valid} onClick={()=>run(async signal=>{
          const id=await sessionId(event.uid);
          if (signal.aborted) return;
          await saveCalendarSession({id,localDate:event.date,date:new Date(event.start).toISOString(),
            movements:items.map(m=>({...m,sets:m.sets.map(s=>({...s,done:finished}))}))},finished,owner);
          close(finished?'리포트에 완료 기록을 저장했어요.':'이 브라우저에 운동 계획을 저장했어요.');
        })}>{finished?'완료 기록 저장':'운동 계획 저장'}</Button>
      </>}
      {(busy || message) && <p role="status" className="text-sm text-primary">{busy?'처리 중…':message}</p>}
    </fieldset>
  </Sheet>;
}
