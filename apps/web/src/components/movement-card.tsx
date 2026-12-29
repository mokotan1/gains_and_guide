import { useState } from 'react';
import { Check, ChevronDown, Dumbbell, Minus, Plus, Trash2 } from 'lucide-react';
import { newSet, validSet, type ExerciseSet, type Movement } from '@/lib/workout';
import { Button } from '@/components/ui/button';

export function MovementCard({ item, confirmed, change, remove, pick }: {
  item: Movement;
  confirmed: ReadonlySet<string>;
  change: (item: Movement) => void;
  remove: () => void;
  pick: () => void;
}) {
  const [error, setError] = useState('');
  function update(row: ExerciseSet, patch: Partial<ExerciseSet>) {
    setError('');
    change({ ...item, sets: item.sets.map(s => s.key === row.key ? { ...s, ...patch } : s) });
  }

  return <section className="panel movement">
    <div className="flex items-center gap-3">
      <span className="grid size-11 shrink-0 place-items-center rounded-xl bg-mint text-primary"><Dumbbell /></span>
      <h2 className="min-w-0">
        <button className="flex items-center gap-2 text-left" onClick={pick}>
          {item.name}<ChevronDown size={20} className="shrink-0 text-muted" />
        </button>
      </h2>
      <Button aria-label={item.name+' 삭제'} className="ml-auto shrink-0" variant="ghost" size="icon" onClick={remove}><Trash2 /></Button>
    </div>
    <div className="set-grid headings"><span>세트</span><span>중량 (kg)</span><span>횟수</span><span>완료</span></div>
    {item.sets.map((row,i) => (
      <div className="set-grid set-row" key={row.key} data-done={confirmed.has(row.key)}>
        <span className="font-semibold">{i+1}</span>
        {(['kg','reps'] as const).map(field =>
          <input key={field} aria-label={`${item.name} ${i+1}세트 ${field === 'kg' ? '중량' : '횟수'}`}
            inputMode={field === 'kg' ? 'decimal' : 'numeric'} placeholder="–" value={row[field]}
            maxLength={field === 'kg' ? 8 : 4} autoComplete="off"
            onChange={e => update(row, { [field]: e.target.value.replace(',', '.'), done: false })} />)}
        <button className="done" aria-label={`${i+1}세트 완료`} aria-pressed={confirmed.has(row.key)}
          disabled={row.done !== confirmed.has(row.key)} onClick={() => {
          if (!validSet(row)) {
            setError(`${i+1}세트 중량과 횟수를 확인해 주세요. 맨몸 운동은 0kg으로 입력하세요.`);
            return;
          }
          update(row, { done: !row.done });
        }}><Check size={20} strokeWidth={3} /></button>
        <button className="remove-set" aria-label={`${i+1}세트 삭제`} disabled={item.sets.length === 1}
          onClick={() => {
            if ((row.done || row.kg || row.reps) && !confirm('입력한 세트를 삭제할까요?')) return;
            setError('');
            change({ ...item, sets: item.sets.filter(r => r.key !== row.key) });
          }}><Minus size={17} /></button>
      </div>
    ))}
    {error && <p className="mt-3 text-sm text-red-700" role="alert">{error}</p>}
    <Button variant="outline" className="mt-4 w-full border-dashed text-primary" onClick={() => change({ ...item, sets: [...item.sets, newSet()] })}>
      <Plus /> 세트 추가
    </Button>
  </section>;
}
