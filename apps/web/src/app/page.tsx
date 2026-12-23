'use client';

import { useEffect, useState } from 'react';
import Image from 'next/image';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { CalendarDays, ChartNoAxesColumn, Check, CircleCheck, Dumbbell, HardDrive, History, Plus, Weight } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { MovementCard } from '@/components/movement-card';
import { Picker } from '@/components/picker';
import { RestTimer } from '@/components/rest-timer';
import { useLog } from '@/lib/store';
import { movement, summary } from '@/lib/workout';

function koreanDate(iso: string) {
  return new Date(iso).toLocaleDateString('ko-KR', {
    year: 'numeric', month: 'long', day: 'numeric', weekday: 'long',
  });
}

export default function Page() {
  const [client] = useState(() => new QueryClient());
  const [past, setPast] = useState(false);
  const [picker, setPicker] = useState<string | null>(null);
  const { draft, history, saving, error, update, finish, init } = useLog();
  useEffect(() => { void init(); }, [init]);
  const items = draft?.movements ?? [];
  const metrics = summary(items);

  async function save() {
    if (items.some(m => m.sets.some(s => !s.done && (s.kg || s.reps))) &&
        !confirm('완료하지 않은 세트가 있습니다. 체크한 세트만 저장할까요?')) return;
    await finish();
    if (!useLog.getState().error) {
      setPast(true);
      window.scrollTo(0, 0);
    }
  }

  return <QueryClientProvider client={client}>
    <header className="masthead">
      <div className="wrap flex items-center">
        <div className="brand">
          <Image src="/mark.svg" alt="" width={40} height={40} loading="eager" className="rounded-xl bg-[#142d30]" />
          Gains &amp; Guide
        </div>
        <nav aria-label="운동">
          <button aria-pressed={!past} onClick={() => setPast(false)}><Dumbbell />운동 기록</button>
          <button aria-pressed={past} onClick={() => setPast(true)}><History />운동 내역</button>
        </nav>
        <span className="storage"><HardDrive /> 이 브라우저에만 저장</span>
      </div>
    </header>
    <main className="wrap">
      <section className="hero">
        <p><CalendarDays size={17} />{draft && koreanDate(draft.date)}</p>
        <h1>{past ? '운동 내역' : '오늘의 운동'}</h1>
        <Button variant="accent" disabled={!draft || saving} onClick={() => past ? setPast(false) : setPicker('new')}>
          <Plus />{past ? '운동 기록하기' : '운동 추가'}
        </Button>
      </section>
      {error && <p role="alert" className="mb-4 text-red-700">{error}</p>}
      {!draft && <p role="status">기록을 불러오는 중…</p>}
      {past && <section className="grid gap-4">
        {!history.length && <div className="panel text-center">아직 저장한 운동이 없습니다.</div>}
        {history.map(session => (
          <article className="panel" key={session.id}>
            <h2><CircleCheck />{koreanDate(session.date)}</h2>
            {session.movements.map(m => <div key={m.key} className="mt-4 border-t border-line pt-4">
              <strong>{m.name}</strong>
              <p className="mt-1 text-muted">{m.sets.map(s => s.kg+'kg × '+s.reps+'회').join(' · ')}</p>
            </div>)}
          </article>
        ))}
      </section>}
      <div className="workspace" hidden={past || !draft}>
        <div className="grid content-start gap-5">
          {!items.length && <div className="panel text-center">운동을 추가해 첫 세트를 기록하세요.</div>}
          {items.map(item => <MovementCard key={item.key} item={item}
            pick={() => setPicker(item.key)}
            change={value => update(items.map(m => m.key === item.key ? value : m))}
            remove={() => {
              if (confirm(item.name+' 운동을 삭제할까요?')) update(items.filter(m => m.key !== item.key));
            }} />)}
        </div>
        <aside className="grid content-start gap-5">
          <section className="panel">
            <h2><ChartNoAxesColumn />운동 요약</h2>
            <dl className="my-5 grid gap-3">
              <div><dt><CircleCheck />완료 세트</dt><dd>{metrics.count} <span>/ {metrics.total} 세트</span></dd></div>
              <div><dt><Dumbbell />총 반복</dt><dd>{metrics.reps} <span>회</span></dd></div>
              <div><dt><Weight />총 볼륨</dt><dd>{metrics.volume.toLocaleString('ko-KR')} <span>kg</span></dd></div>
            </dl>
            <Button className="w-full" disabled={!metrics.count || saving} onClick={save}>
              <Check />{saving ? '저장 중…' : '운동 저장'}
            </Button>
          </section>
          {draft && <RestTimer />}
        </aside>
      </div>
      {picker && <Picker replace={picker !== 'new'} close={() => setPicker(null)} select={exercise => {
        if (picker === 'new') update([...items, movement(exercise)]);
        else update(items.map(m => m.key === picker ? { ...m, ...exercise } : m));
        setPicker(null);
      }} />}
    </main>
  </QueryClientProvider>;
}
