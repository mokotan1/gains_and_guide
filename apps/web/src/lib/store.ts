import { recordsDatabaseName } from './records-target';
import Dexie, { type Table } from 'dexie';
import { create } from 'zustand';
import { completed, newSession, type Session, type Movement } from './workout';
import { dayKey } from './nutrition';

type Draft = Session & { revision?: string };

class LocalLog extends Dexie {
  drafts!: Table<Draft, string>;
  history!: Table<Session, string>;

  constructor() {
    super(recordsDatabaseName('gains-guide-local-v1'));
    this.version(1).stores({ drafts: '', history: 'id,date' });
  }
}

type State = {
  draft?: Draft;
  committed?: Draft;
  history: Session[];
  error?: string;
  pendingWrites: number;
  saving: boolean;
  init: () => Promise<void>;
  update: (movements: Movement[]) => void;
  finish: () => Promise<void>;
};

let db: LocalLog;
const storageError = '브라우저 저장소를 사용할 수 없습니다. 사이트 저장 권한과 남은 공간을 확인해 주세요.';
const staleError = '다른 탭의 기록과 충돌했습니다. 이 탭에서 입력한 내용을 확인한 뒤 새로고침해 주세요.';

// Compare inside the same transaction as the write so a stale tab cannot
// overwrite a newer edit or remove a different session's draft.
async function checkRevision(expected: Draft) {
  const stored = await db.drafts.get('current');
  if (stored?.revision !== expected.revision || (stored && stored.id !== expected.id)) {
    throw new Error(staleError);
  }
}

export const useLog = create<State>((set, get) => ({
  history: [],
  pendingWrites: 0,
  saving: false,
  async init() {
    if (db) return;
    db = new LocalLog();
    try {
      const draft = await db.drafts.get('current') ?? newSession();
      const history = await db.history.orderBy('date').reverse().toArray();
      set({ draft, committed: draft, history });
    } catch {
      set({ draft: newSession(), error: storageError });
    }
  },
  update(movements) {
    const { draft, saving } = get();
    if (!draft || saving) return;
    const next = { ...draft, movements, revision: crypto.randomUUID() };
    set(state => ({ draft: next, pendingWrites: state.pendingWrites + 1 }));
    void db.transaction('rw', db.drafts, async () => {
      await checkRevision(draft);
      await db.drafts.put(next, 'current');
    }).then(() => {
      // Keep text inputs responsive, but only confirm sets after IndexedDB commits.
      if (get().draft?.id === next.id) set({ committed: next });
    }).catch(error => set({ error: error.message === staleError ? staleError : storageError }))
      .finally(() => set(state => ({ pendingWrites: state.pendingWrites - 1 })));
  },
  async finish() {
    const { draft, saving } = get();
    if (!draft || saving) return;
    const record = completed(draft);
    if (!record.movements.length) return;
    set({ saving: true });
    try {
      await db.transaction('rw', db.history, db.drafts, async () => {
        await checkRevision(draft);
        record.localDate = dayKey(new Date(record.date));
        await db.history.add(record);
        await db.drafts.delete('current');
      });
      const fresh = newSession();
      set(state => ({ history: [record, ...state.history], draft: fresh, committed: fresh, error: undefined }));
    } catch (error) {
      set({ error: error instanceof Error && error.message === staleError ? staleError : storageError });
    } finally {
      set({ saving: false });
    }
  },
}));

export async function importSession(session: Session) {
  // add() fails on a concurrent import, so a saved workout is never replaced.
  await db.history.add(session);
  useLog.setState({history:await db.history.orderBy('date').reverse().toArray()});
}

const planKey = (id: string) => 'calendar:' + id;

export async function calendarPlans() {
  return db.drafts.where(':id').startsWith('calendar:').sortBy('date');
}

export async function saveCalendarSession(session: Session, finished: boolean) {
  await db.transaction('rw', db.drafts, db.history, async () => {
    if (await db.history.get(session.id) || await db.drafts.get(planKey(session.id)) ||
        (await db.drafts.get('current'))?.id === session.id)
      throw Error('이미 가져온 일정이에요.');
    if (finished) {
      if (!session.localDate || session.localDate > dayKey()) throw Error('미래 일정은 계획으로만 저장할 수 있어요.');
      await db.history.add(session);
    } else await db.drafts.add(session, planKey(session.id));
  });
  if (finished) useLog.setState({history:await db.history.orderBy('date').reverse().toArray()});
}

export async function startCalendarPlan(id: string) {
  const {draft, saving, pendingWrites, error} = useLog.getState();
  if (!draft || saving || pendingWrites || error || draft.revision)
    throw Error('진행 중인 운동을 먼저 저장해 주세요.');
  useLog.setState({saving:true});
  try {
    const next = await db.transaction('rw', db.drafts, db.history, async () => {
      await checkRevision(draft);
      const plan = await db.drafts.get(planKey(id));
      if (!plan || await db.history.get(id)) throw Error(staleError);
      const next = {...plan, date:new Date().toISOString(), localDate:dayKey(), revision:crypto.randomUUID()};
      await db.drafts.add(next, 'current');
      await db.drafts.delete(planKey(id));
      return next;
    });
    useLog.setState({draft:next, committed:next});
  } finally {
    useLog.setState({saving:false});
  }
}
