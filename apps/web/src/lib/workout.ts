export type Exercise = { id: string; name: string };
export type ExerciseSet = { key: string; kg: string; reps: string; done: boolean };
export type Movement = Exercise & { key: string; sets: ExerciseSet[] };
export type Session = { id: string; date: string; localDate?: string; movements: Movement[] };

// The original unscoped draft belongs to the signed-out workspace.
export const currentDraftKey = (uid?: string) => uid ? 'current:' + uid : 'current';

export function newSet(): ExerciseSet {
  return { key: crypto.randomUUID(), kg: '', reps: '', done: false };
}

export function movement(exercise: Exercise): Movement {
  return { ...exercise, key: crypto.randomUUID(), sets: Array.from({ length: 3 }, newSet) };
}

export function newSession(): Session {
  return {
    id: crypto.randomUUID(),
    date: new Date().toISOString(),
    movements: [movement({ id: 'Barbell Squat', name: '백 스쿼트' })],
  };
}

export function validSet({ kg, reps }: ExerciseSet) {
  return /^\d{1,4}(\.\d{1,3})?$/.test(kg) && /^\d{1,4}$/.test(reps) && Number(reps) > 0;
}

export function summary(movements: Movement[]) {
  const sets = movements.flatMap(m => m.sets);
  const done = sets.filter(s => s.done && validSet(s));
  return {
    count: done.length,
    total: sets.length,
    reps: done.reduce((n, s) => n + Number(s.reps), 0),
    volume: done.reduce((n, s) => n + Math.round(Number(s.kg) * 1000) * Number(s.reps), 0) / 1000,
  };
}

export function completed(session: Session) {
  return {
    ...session,
    movements: session.movements
      .map(m => ({ ...m, sets: m.sets.filter(s => s.done && validSet(s)) }))
      .filter(m => m.sets.length),
  };
}

export function search(catalog: Exercise[], query: string) {
  const normalize = (s: string) => s.toLowerCase().replace(/\s/g, '');
  const term = normalize(query);
  return catalog.filter(x => normalize(x.name).includes(term) || normalize(x.id).includes(term));
}
