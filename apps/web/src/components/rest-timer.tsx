import { useEffect, useState } from 'react';
import { Pause, Pencil, Play, RotateCcw, Timer } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useFeed } from '@/lib/records-sync';
import { recordsDatabaseName } from '@/lib/records-target';
import { atTime, clearExpiredRest, freshRest, restoreRest, resumeRest, saveRest, type RestState } from '@/lib/rest-timer';

function DurationForm({ apply, cancel }: { apply: (seconds: number) => void; cancel: () => void }) {
  const [error, setError] = useState('');
  return <form className="mt-4" onChange={() => setError('')}
    onKeyDown={event => { if (event.key === 'Escape') cancel(); }}
    onSubmit={event => {
      event.preventDefault();
      const data = new FormData(event.currentTarget);
      const minutes = String(data.get('minutes')).trim();
      const seconds = String(data.get('seconds')).trim();
      if (![minutes, seconds].every(value => /^[0-9]{0,2}$/.test(value)) || Number(seconds) >= 60) {
        setError('분은 0~99, 초는 0~59 사이의 숫자를 입력하세요.');
        return;
      }
      const total = Number(minutes) * 60 + Number(seconds);
      if (!total) return setError('1초 이상 입력하세요.');
      apply(total);
    }}>
    <div className="grid grid-cols-2 gap-3">
      {(['minutes', 'seconds'] as const).map(name => (
        <label key={name} className="flex items-center gap-2 rounded-xl border border-line px-3 text-muted focus-within:border-primary">
          <input name={name} inputMode="numeric" placeholder="0" autoComplete="off"
            autoFocus={name === 'minutes'} className="h-12 min-w-0 flex-1 text-center text-xl font-semibold text-[#172e2a]" />
          {name === 'minutes' ? '분' : '초'}
        </label>
      ))}
    </div>
    {error && <p role="alert" className="mt-2 text-sm text-red-700">{error}</p>}
    <div className="mt-3 grid grid-cols-2 gap-3">
      <Button variant="outline" onClick={cancel}>취소</Button>
      <Button type="submit">적용</Button>
    </div>
  </form>;
}

export function RestTimer() {
  const uid = useFeed(s => s.uid);
  const storageKey = recordsDatabaseName('gains-guide.rest-timer.v1') + ':' + (uid ? 'user:' + uid : 'guest');
  return <AccountTimer key={storageKey} storageKey={storageKey} />;
}

function AccountTimer({ storageKey }: { storageKey: string }) {
  const [timer, setTimer] = useState(() => restoreRest(storageKey));
  const [editing, setEditing] = useState<'running' | 'stopped' | null>(null);
  const { deadline, duration } = timer;
  const remaining = Math.ceil(timer.remainingMs / 1000);

  useEffect(() => {
    if (!remaining) clearExpiredRest(storageKey);
  }, [remaining, storageKey]);

  useEffect(() => {
    if (deadline === null) return;
    const tick = () => {
      const now = Date.now();
      setTimer(current => {
        if (current.deadline !== deadline) return current;
        const next = atTime(current, now);
        return Math.ceil(next.remainingMs / 1000) === Math.ceil(current.remainingMs / 1000) ? current : next;
      });
    };
    const interval = window.setInterval(tick, 200);
    document.addEventListener('visibilitychange', tick);
    window.addEventListener('pageshow', tick);
    return () => {
      clearInterval(interval);
      document.removeEventListener('visibilitychange', tick);
      window.removeEventListener('pageshow', tick);
    };
  }, [deadline]);

  function commit(next: RestState, selected = false) {
    saveRest(storageKey, next, selected);
    setTimer(next);
  }

  function reset(seconds: number, resume = false) {
    const next = freshRest(seconds);
    commit(resume ? resumeRest(next, Date.now()) : next, true);
  }

  function toggle() {
    const now = Date.now();
    commit(deadline ? { ...atTime(timer, now), deadline: null } : resumeRest(timer, now));
  }

  function edit() {
    const current = atTime(timer, Date.now());
    setEditing(current.deadline ? 'running' : 'stopped');
    if (deadline) commit({ ...current, deadline: null });
  }

  return <section className="panel timer">
    <div className="flex flex-wrap items-center justify-between gap-1">
      <h2><Timer /> 휴식 타이머</h2>
      {!editing && <button className="flex min-h-9 items-center gap-1 text-sm font-semibold text-primary"
        onClick={edit}><Pencil size={15} />직접 입력</button>}
    </div>
    {editing ? <DurationForm
      cancel={() => {
        if (editing === 'running') commit(resumeRest(timer, Date.now()));
        setEditing(null);
      }}
      apply={seconds => {
        reset(seconds, editing === 'running');
        setEditing(null);
      }}
    /> : <>
    <div className="my-4 flex items-center gap-2">
      <strong className="mr-auto text-4xl tracking-tight tabular-nums" role="timer">
        {[Math.floor(remaining / 60), remaining % 60].map(n => String(n).padStart(2, '0')).join(':')}
      </strong>
      <Button size="icon" variant="outline" aria-label="타이머 초기화" onClick={() => reset(duration)}><RotateCcw /></Button>
      <Button size="icon" aria-label={deadline ? '휴식 일시정지' : '휴식 시작'} onClick={toggle}>
        {deadline ? <Pause fill="currentColor" /> : <Play fill="currentColor" />}
      </Button>
    </div>
    <div className="flex gap-2">
      {[60,90,120].map((seconds,i) =>
        <button key={seconds} className="preset" aria-pressed={duration === seconds} onClick={() => reset(seconds)}>
          {['1분','1분 30초','2분'][i]}
        </button>)}
    </div>
    <span role="status" className="sr-only">{!remaining && '휴식이 끝났습니다.'}</span>
    </>}
  </section>;
}
