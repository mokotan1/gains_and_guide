'use client';

import { useEffect, useState, useSyncExternalStore } from 'react';
import Image from 'next/image';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { CalendarDays, ChartNoAxesColumn, ChartNoAxesCombined, Check, CircleCheck, CircleUserRound, Dumbbell, Plus, Utensils, Weight } from 'lucide-react';
import { WorkoutReport } from '@/components/workout-report';
import { NutritionDiary } from '@/components/nutrition/diary';
import { Button } from '@/components/ui/button';
import { MovementCard } from '@/components/movement-card';
import { Picker } from '@/components/picker';
import { RestTimer } from '@/components/rest-timer';
import { useLog } from '@/lib/store';
import { observeDeviceClear } from '@/lib/clear-device';
import { captureAutoSend } from '@/lib/auto-send';
import { workoutRecords } from '@/lib/records';
import { useFeed, useRecordsFeed, withAccountWorkouts } from '@/lib/records-sync';
import { dayKey } from '@/lib/nutrition';
import { EmailAccess, emailScreen } from '@/components/email-access';
import { hasSocialCallback } from '@/lib/records-auth';
import { previewMode } from '@/lib/records-target';
import { currentDraftKey, movement, summary, type Movement } from '@/lib/workout';

function subscribeTab(notify: () => void) {
  window.addEventListener('hashchange', notify);
  return () => window.removeEventListener('hashchange', notify);
}
function koreanDate(iso: string) {
  return new Date(iso).toLocaleDateString('ko-KR', {
    year: 'numeric', month: 'long', day: 'numeric', weekday: 'long',
  });
}

export default function Page() {
  const email = useSyncExternalStore(subscribeTab, emailScreen, () => false);
  return email && !previewMode ? <EmailAccess /> : <RecordsPage />;
}

function RecordsPage() {
  const [client] = useState(() => new QueryClient());
  const tab = useSyncExternalStore(subscribeTab, () => hasSocialCallback() ? '#profile' : window.location.hash, () => '');
  const past = tab === '#history' || tab === '#report';
  const eating = tab === '#nutrition';
  const profile = tab === '#profile';
  const [selectedDay, selectDay] = useState<string>();
  const setPast = (show: boolean) => { window.location.hash = show ? 'report' : 'workout'; };
  const [selection, setSelection] = useState<{ target: string; draftId: string }>();
  const log = useLog();
  const { history: deviceHistory, saving, pendingWrites, init } = log;
  const [historyDay, setHistoryDay] = useState('');
  const { uid, rows, legacy, message, authReady } = useFeed();
  const { draft, committed, error } = authReady && log.owner?.key === currentDraftKey(uid)
    ? log : { draft: undefined, committed: undefined, error: undefined };
  const picker = draft && selection?.draftId === draft.id ? selection.target : null;
  function setPicker(target: string | null) {
    setSelection(target && draft ? { target, draftId: draft.id } : undefined);
  }
  const update = (movements: Movement[]) => log.update(draft, movements);
  const filter = uid ? historyDay : '';
  useRecordsFeed(past ? filter || undefined : selectedDay);
  const allHistory = withAccountWorkouts(deviceHistory, rows, legacy);
  const history = allHistory
    .filter(s => !filter || (s.localDate ?? dayKey(new Date(s.date))) === filter);
  useEffect(() => {
    // Clear the old editor synchronously when authentication changes, before
    // loading the new draft. A restored login must never flash the guest draft.
    function syncOwner(feed: ReturnType<typeof useFeed.getState>) {
      if (feed.authReady) void init(feed.uid);
    }
    syncOwner(useFeed.getState());
    return useFeed.subscribe((feed, previous) => {
      if (feed.uid !== previous.uid || feed.authReady !== previous.authReady) syncOwner(feed);
    });
  }, [init]);
  useEffect(observeDeviceClear, []);
  useEffect(() => {
    function warn(event: BeforeUnloadEvent) {
      event.preventDefault();
      event.returnValue = true;
    }
    // Subscribe synchronously so even a reload in the input event is covered.
    function syncGuard({ pendingWrites, saving }: ReturnType<typeof useLog.getState>) {
      if (pendingWrites || saving) window.addEventListener('beforeunload', warn);
      else window.removeEventListener('beforeunload', warn);
    }
    syncGuard(useLog.getState());
    const unsubscribe = useLog.subscribe(syncGuard);
    return () => {
      unsubscribe();
      window.removeEventListener('beforeunload', warn);
    };
  }, []);
  const items = draft?.movements ?? [];
  const metrics = summary(committed?.movements ?? []);
  const confirmed = new Set(committed?.movements.flatMap(m => m.sets.filter(s => s.done).map(s => s.key)));

  async function save() {
    if (items.some(m => m.sets.some(s => !s.done && (s.kg || s.reps))) &&
        !confirm('완료하지 않은 세트가 있습니다. 체크한 세트만 저장할까요?')) return;
    const send = captureAutoSend();
    const saved = await log.finish(draft);
    if (saved && useLog.getState().owner === log.owner) {
      const row = workoutRecords([saved])[0];
      if (row) send(row);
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
        <nav aria-label="기록 메뉴">
          <button aria-pressed={!past && !eating && !profile} onClick={() => setPast(false)}><Dumbbell />운동 기록</button>
          <button aria-pressed={past} onClick={() => setPast(true)}><ChartNoAxesCombined />리포트</button>
          <button aria-pressed={eating} onClick={() => { window.location.hash = 'nutrition'; }}><Utensils />식단</button>
          <button aria-pressed={profile} onClick={() => { window.location.hash = 'profile'; }}><CircleUserRound />프로필</button>
        </nav>
        {message && <span className="storage" role="status">{message}</span>}
      </div>
    </header>
    <main className="wrap">
      {(eating || profile) && <NutritionDiary profile={profile} selected={selectedDay} select={selectDay} />}
      <div hidden={eating || profile}>
      {!past && <section className="hero">
        <p><CalendarDays size={17} />{draft && koreanDate(draft.date)}</p>
        <h1>오늘의 운동</h1>
        <Button variant="accent" disabled={!draft || saving} onClick={() => setPicker('new')}>
          <Plus />운동 추가
        </Button>
      </section>}
      {error && <p role="alert" className="mb-4 text-red-700">{error}</p>}
      {!draft && <p role="status">기록을 불러오는 중…</p>}
      {past && <WorkoutReport key={uid ?? 'local'} history={allHistory} date={filter || undefined}
        onDateChange={uid ? setHistoryDay : undefined}>
        <section className="grid gap-4">
        <Button variant="outline" onClick={() => setPast(false)}><Plus />운동 기록하기</Button>
        {uid && <div className="panel grid gap-2">
          <h2>앱에서 보낸 운동</h2>
          <p>계정에 보낸 운동을 자동으로 불러옵니다. 날짜를 선택하면 그날의 기록만 볼 수 있어요.</p>
          <div className="flex flex-wrap items-center gap-3">
            <input type="date" aria-label="운동 내역 날짜" value={filter} min="1900-01-01" max="2200-12-31"
              onChange={e => setHistoryDay(e.target.value)} />
            {filter && <Button variant="outline" onClick={() => setHistoryDay('')}>날짜 해제</Button>}
          </div>
        </div>}
        {!history.length && <div className="panel text-center">아직 저장한 운동이 없습니다.</div>}
        {history.map(session => (
          <article className="panel" key={session.id}>
            <h2><CircleCheck />{koreanDate(session.localDate ? session.localDate+'T12:00:00' : session.date)}
              {!deviceHistory.includes(session) && <small>계정 기록</small>}
            </h2>
            {session.movements.map(m => <div key={m.key} className="mt-4 border-t border-line pt-4">
              <strong>{m.name}</strong>
              <p className="mt-1 text-muted">{m.sets.map(s => s.kg+'kg × '+s.reps+'회').join(' · ')}</p>
            </div>)}
          </article>
        ))}
      </section></WorkoutReport>}
      <div className="workspace" hidden={past || !draft} aria-busy={pendingWrites > 0 || saving}>
        <div className="grid content-start gap-5">
          {!items.length && <div className="panel text-center">운동을 추가해 첫 세트를 기록하세요.</div>}
          {items.map(item => <MovementCard key={item.key} item={item} confirmed={confirmed}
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
            <Button className="w-full" disabled={!metrics.count || saving || draft !== committed} onClick={save}>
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
      </div>
    </main>
    <footer className="wrap py-6 text-center text-sm text-muted">
      <a href="/privacy.html" target="_blank" rel="noopener noreferrer" className="underline underline-offset-4">개인정보 처리방침</a>
    </footer>
  </QueryClientProvider>;
}
