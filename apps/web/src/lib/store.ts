import { recordsDatabaseName } from './records-target';
import Dexie, { type Table } from 'dexie';
import { create } from 'zustand';
import { completed, currentDraftKey, newSession, type Session, type Movement } from './workout';
import { dayKey } from './nutrition';

type Draft = Session & { revision?: string };
type Owner = { key: string };

class LocalLog extends Dexie {
  drafts!: Table<Draft, string>;
  history!: Table<Session, string>;

  constructor() {
    super(recordsDatabaseName('gains-guide-local-v1'));
    this.version(1).stores({ drafts: '', history: 'id,date' });
  }
}

type State = {
  owner?: Owner;
  draft?: Draft;
  committed?: Draft;
  history: Session[];
  error?: string;
  pendingWrites: number;
  saving: boolean;
  init: (uid?: string) => Promise<void>;
  update: (expected: Draft | undefined, movements: Movement[]) => void;
  finish: (expected: Draft | undefined) => Promise<Session | undefined>;
};

let db: LocalLog;
const storageError = '브라우저 저장소를 사용할 수 없습니다. 사이트 저장 권한과 남은 공간을 확인해 주세요.';
const staleError = '다른 탭의 기록과 충돌했습니다. 이 탭에서 입력한 내용을 확인한 뒤 새로고침해 주세요.';

// Compare inside the same transaction as the write so a stale tab cannot
// overwrite a newer edit or remove a different session's draft.
async function checkRevision(owner: Owner, expected: Draft) {
  const stored = await db.drafts.get(owner.key);
  if (stored?.revision !== expected.revision || (stored && stored.id !== expected.id)) {
    throw new Error(staleError);
  }
}

// Device deletion and beforeunload must still wait for the previous owner's
// transaction. Only the active editor may clear its own saving indicator.
function beginSave() {
  useLog.setState(state => ({ saving: true, pendingWrites: state.pendingWrites + 1 }));
}

function endSave(owner: Owner) {
  useLog.setState(state => ({
    saving: state.owner === owner ? false : state.saving,
    pendingWrites: state.pendingWrites - 1,
  }));
}

export const useLog = create<State>((set, get) => ({
  history: [],
  pendingWrites: 0,
  saving: false,
  async init(uid) {
    const key = currentDraftKey(uid);
    if (get().owner?.key === key) return;
    // Identity changes even on A -> B -> A, so a late callback cannot
    // publish results in a later editor for the same account.
    const owner = { key };
    set({ owner, draft: undefined, committed: undefined, error: undefined, saving: false });
    try {
      db ??= new LocalLog();
      const [stored, history] = await db.transaction('r', db.drafts, db.history, () => Promise.all([
        db.drafts.get(key), db.history.orderBy('date').reverse().toArray(),
      ]));
      if (get().owner !== owner) return;
      const draft = stored ?? newSession();
      set({ draft, committed: draft, history });
    } catch {
      if (get().owner === owner) set({ draft: newSession(), error: storageError });
    }
  },
  update(expected, movements) {
    const { owner, draft, saving } = get();
    if (!owner || !draft || draft !== expected || saving) return;
    const next = { ...draft, movements, revision: crypto.randomUUID() };
    set(state => ({ draft: next, pendingWrites: state.pendingWrites + 1 }));
    void db.transaction('rw', db.drafts, async () => {
      await checkRevision(owner, draft);
      await db.drafts.put(next, owner.key);
    }).then(() => {
      // Keep text inputs responsive, but only confirm sets after IndexedDB commits.
      if (get().owner === owner && get().draft?.id === next.id) set({ committed: next });
    }).catch(error => {
      if (get().owner === owner) set({ error: error.message === staleError ? staleError : storageError });
    }).finally(() => set(state => ({ pendingWrites: state.pendingWrites - 1 })));
  },
  async finish(expected) {
    const { owner, draft, committed, saving } = get();
    if (!owner || !draft || draft !== expected || draft !== committed || saving) return;
    const record = completed(draft);
    if (!record.movements.length) return;
    beginSave();
    try {
      await db.transaction('rw', db.history, db.drafts, async () => {
        await checkRevision(owner, draft);
        record.localDate = dayKey(new Date(record.date));
        await db.history.add(record);
        await db.drafts.delete(owner.key);
      });
      if (get().owner !== owner) return;
      const fresh = newSession();
      set(state => ({ history: [record, ...state.history], draft: fresh, committed: fresh, error: undefined }));
      return record;
    } catch (error) {
      if (get().owner === owner)
        set({ error: error instanceof Error && error.message === staleError ? staleError : storageError });
    } finally {
      endSave(owner);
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
  db ??= new LocalLog();
  return db.drafts.where(':id').startsWith('calendar:').sortBy('date');
}

export async function saveCalendarSession(session: Session, finished: boolean, owner: Owner | undefined) {
  if (!owner || useLog.getState().owner !== owner) throw Error(staleError);
  await db.transaction('rw', db.drafts, db.history, async () => {
    // Calendar IDs and history are shared on this device. Importing an
    // active plan twice would prevent the original draft from finishing.
    if (await db.history.get(session.id) || await db.drafts.get(planKey(session.id)) ||
        await db.drafts.where(':id').startsWith('current').filter(d => d.id === session.id).first())
      throw Error('이미 가져온 일정이에요.');
    if (useLog.getState().owner !== owner) throw Error(staleError);
    if (finished) {
      if (!session.localDate || session.localDate > dayKey()) throw Error('미래 일정은 계획으로만 저장할 수 있어요.');
      await db.history.add(session);
    } else await db.drafts.add(session, planKey(session.id));
  });
  if (finished) useLog.setState({history:await db.history.orderBy('date').reverse().toArray()});
}

export async function startCalendarPlan(id: string, owner: Owner | undefined) {
  const {draft, saving, pendingWrites, error} = useLog.getState();
  if (!owner || useLog.getState().owner !== owner) throw Error(staleError);
  if (!draft || saving || pendingWrites || error || draft.revision)
    throw Error('진행 중인 운동을 먼저 저장해 주세요.');
  beginSave();
  try {
    const next = await db.transaction('rw', db.drafts, db.history, async () => {
      await checkRevision(owner, draft);
      const plan = await db.drafts.get(planKey(id));
      if (!plan || await db.history.get(id)) throw Error(staleError);
      const next = {...plan, date:new Date().toISOString(), localDate:dayKey(), revision:crypto.randomUUID()};
      if (useLog.getState().owner !== owner) throw Error(staleError);
      await db.drafts.add(next, owner.key);
      await db.drafts.delete(planKey(id));
      return next;
    });
    if (useLog.getState().owner !== owner) throw Error(staleError);
    useLog.setState({draft:next, committed:next});
  } finally {
    endSave(owner);
  }
}
