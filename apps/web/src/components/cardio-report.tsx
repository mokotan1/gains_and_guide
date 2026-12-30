import { useEffect, useMemo, useState } from 'react';
import Dexie, { liveQuery, type Table } from 'dexie';
import { Plus } from 'lucide-react';
import { dayKey, fmt } from '@/lib/nutrition';
import { useFeed } from '@/lib/records-sync';
import { recordsDatabaseName } from '@/lib/records-target';
import { cardioWeeks, compareCardio, pace, type Cardio } from '@/lib/workout-report';
import { Sheet } from './nutrition/forms';
import { Button } from './ui/button';

class CardioLog extends Dexie {
  records!: Table<Cardio,string>;
  constructor() {
    super(recordsDatabaseName('gains-guide-cardio-v1'));
    this.version(1).stores({records:'id,date'});
  }
}
let instance: CardioLog | undefined;
const log = () => instance ??= new CardioLog();
const note = 'text-sm leading-relaxed text-muted';
const fields = [
  ['minutes','운동 시간','분',0.01,1440],
  ['distance','실제 거리','km',0.001,2000],
  ['rpe','체감 강도','/ 10',1,10],
  ['heartRate','평균 심박','bpm',1,300],
] as const;

function Editor({item,close}:{item?:Cardio;close:(id?:string)=>void}) {
  const [busy,block] = useState(false);
  const [message,report] = useState('');
  return <Sheet title={item ? '유산소 기록 수정' : '유산소 기록 추가'} close={()=>{ if(!busy) close(); }}>
    <form className="diary-form" onSubmit={async e=>{
      e.preventDefault();
      if (busy) return;
      const data = new FormData(e.currentTarget);
      const value = (name:string) => String(data.get(name) ?? '').trim();
      const row:Cardio = {
        id:item?.id ?? crypto.randomUUID(), created:item?.created ?? Date.now(),
        revision:crypto.randomUUID(), date:value('date'), activity:value('activity'), course:value('course'),
      };
      if (!row.activity) return report('종목을 입력하세요.');
      for (const [key,label,,min,max] of fields) {
        if (!value(key)) continue;
        const n = Number(value(key));
        if (!Number.isFinite(n) || n < min || n > max) return report(label+' 값을 확인하세요.');
        row[key] = n;
      }
      if (!row.minutes && !row.distance) return report('운동 시간 또는 거리를 입력하세요.');
      block(true);
      try {
        const db = log();
        await db.transaction('rw',db.records,async ()=>{
          if (!item) await db.records.add(row);
          else {
            if ((await db.records.get(row.id))?.revision !== item.revision) throw Error('conflict');
            await db.records.put(row);
          }
        });
        close(row.id);
      } catch (error) {
        report(error instanceof Error && error.message === 'conflict' ?
          '다른 탭에서 수정했어요. 창을 닫고 최신 기록을 다시 확인하세요.' : '저장하지 못했어요. 브라우저 저장 권한을 확인하세요.');
        block(false);
      }
    }}>
      <p className={note}>이 브라우저에만 저장돼요. 같은 코스나 기구는 같은 이름으로 입력하세요.</p>
      <label className="diary-field">날짜<span><input name="date" type="date" required min="1900-01-01" max={dayKey()} defaultValue={item?.date ?? dayKey()}/></span></label>
      <label className="diary-field">종목<span><input name="activity" required maxLength={60} placeholder="러닝, 걷기, 자전거" defaultValue={item?.activity}/></span></label>
      <label className="diary-field">코스 또는 기구 이름<span><input name="course" maxLength={100} defaultValue={item?.course}/></span></label>
      <div className="field-pair">
        {fields.map(([key,label,unit,min,max])=><label key={key} className="diary-field">{label}<span>
          <input type="number" inputMode="decimal" step="any" min={min} max={max} name={key} defaultValue={item?.[key]}/>
          <small>{unit}</small>
        </span></label>)}
      </div>
      {message && <p role="alert">{message}</p>}
      <Button disabled={busy} type="submit">유산소 기록 저장</Button>
    </form>
  </Sheet>;
}

function Weekly({rows}:{rows:Cardio[]}) {
  const [metric,select] = useState<'minutes'|'load'>('minutes');
  const weeks = cardioWeeks(rows,dayKey());
  const peak = Math.max(1,...weeks.map(w => w[metric] ?? 0));
  return <section className="panel grid min-w-0 content-start gap-4">
    <h2>주간 유산소</h2>
    <div className="flex gap-1">
      <button className="preset" aria-pressed={metric==='minutes'} onClick={()=>select('minutes')}>운동 시간</button>
      <button className="preset" aria-pressed={metric==='load'} onClick={()=>select('load')}>운동 부하</button>
    </div>
    {weeks.map(w=>{
      const n = w[metric];
      const partial = (metric === 'minutes' ? w.timed : w.rated) < w.count;
      return <div key={w.date} className="grid gap-1 text-sm tabular-nums">
        <div className="flex justify-between gap-1">
          <span>{w.date.slice(5).replace('-','/')} 주 · {w.count}회</span>
          <strong>{n == null ? '—' : fmt(n,2)+(metric==='minutes'?'분':'')+(partial?' (일부)':'')}</strong>
        </div>
        <div className="h-2 rounded-full bg-mint">
          <div className="h-full rounded-full bg-primary" style={{width:(n ?? 0)*100/peak+'%'}}/>
        </div>
      </div>;
    })}
    <p className={note}>{metric==='minutes' ? '월요일부터 일요일까지 합산해요. 시간이 없는 기록은 제외해요.' :
      '운동 시간(분)과 체감 강도를 곱해 합산해요. 두 값이 모두 있는 기록만 포함해요.'}</p>
  </section>;
}

function Details({item,rows}:{item:Cardio;rows:Cardio[]}) {
  const comparison = compareCardio(item,rows);
  const speed = item.distance && item.minutes ? item.distance*60/item.minutes : undefined;
  return <>
    {item.course && <p className="wrap-anywhere text-muted">{item.course}</p>}
    <dl className="grid gap-2">
      {fields.map(([key,label,unit])=><div key={key}><dt>{label}</dt><dd>{item[key] == null ? '—' : fmt(item[key],3)+' '+unit}</dd></div>)}
      <div><dt>평균 페이스</dt><dd>{pace(item)}</dd></div>
      <div><dt>평균 속도</dt><dd>{speed ? fmt(speed,2)+' km/h' : '—'}</dd></div>
    </dl>
    <h3 className="border-t border-line pt-4">같은 조건의 기록</h3>
    {!comparison ? <p className={note}>시간, 거리, 체감 강도와 코스를 모두 입력하면 비교할 수 있어요.</p> :
      comparison.series.length < 2 ? <p className={note}>같은 종목과 코스에서 강도 차이가 1 이내이고 시간이나 거리가 같은 이전 날짜의 기록이 필요해요.</p> :
      <>
        <p className={note}>{comparison.unit==='km'?'같은 시간에 이동한 거리':'같은 거리를 이동한 시간'} · 체감 강도 차이 1 이내</p>
        {comparison.series.map(s=><div className="flex justify-between" key={s.date}>
          <span>{s.date}</span><b>{fmt(s.value,3)} {comparison.unit}</b>
        </div>)}
      </>}
  </>;
}

export function CardioReport() {
  const health = useFeed(s => s.health);
  const [local,update] = useState<Cardio[]>();
  const [error,fail] = useState(false);
  const [id,select] = useState('');
  const [editor,edit] = useState<Cardio|'new'>();
  const today = dayKey();
  const {rows, accountIds} = useMemo(()=>{
    const merged = new Map(local?.map(row => [row.id, row]));
    const accountIds = new Set<string>();
    // healthRows validates the feed. Keep this overlay out of the device log and editor.
    for (const {kind, id, date, data, version} of health) {
      if (kind !== 'cardio' || date > today) continue;
      accountIds.add(id);
      merged.set(id, {
        ...data, id, date, activity: String(data.activity), course: String(data.course ?? ''),
        created: 0, revision: String(version),
      });
    }
    const rows = [...merged.values()].sort((a,b)=>b.date.localeCompare(a.date)||b.created-a.created);
    return {rows, accountIds};
  },[local, health, today]);
  useEffect(()=>{
    const subscription = liveQuery(()=>log().records.toArray()).subscribe({
      next: update,
      error: ()=>fail(true),
    });
    return ()=>subscription.unsubscribe();
  },[]);
  if (!local && !error) return <p role="status">유산소 기록을 불러오는 중…</p>;
  const current = rows.find(r=>r.id===id) ?? rows[0];
  const fromAccount = current && accountIds.has(current.id);
  return <div className={current ? 'grid min-w-0 grid-cols-1 gap-4 md:grid-cols-2' : 'grid grid-cols-1'}>
    <section className="panel grid min-w-0 content-start gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2>심폐 지구력</h2>
        <Button disabled={error} onClick={()=>edit('new')}><Plus/>유산소 기록 추가</Button>
      </div>
      {error && <p role="alert">기기의 유산소 기록을 읽지 못했어요. 브라우저 저장 권한을 확인하세요.</p>}
      <p className={note}>새 기록은 이 브라우저에 저장돼요. 프로필에서 계정으로 보낼 수 있고, 로그아웃해도 기기 사본은 남아요.</p>
      {!current ? <p>유산소를 기록하면 시간과 거리를 확인할 수 있어요.</p> : <>
        <label className="diary-field">유산소 회차
          <select value={current.id} onChange={e=>select(e.target.value)}>
            {rows.map((r,i)=><option key={r.id} value={r.id}>{r.date} · {r.activity} · {rows.length-i}회차</option>)}
          </select>
        </label>
        <Details item={current} rows={rows}/>
        {fromAccount ? <p className={note}>계정 기록 · 읽기 전용</p> :
          <Button variant="outline" disabled={error} onClick={()=>edit(current)}>비교 조건 수정</Button>}
      </>}
    </section>
    {current && <Weekly rows={rows}/>}
    {editor && (editor==='new' || !accountIds.has(editor.id)) &&
      <Editor item={editor==='new'?undefined:editor} close={result=>{if(result)select(result);edit(undefined);}}/>}
  </div>;
}
