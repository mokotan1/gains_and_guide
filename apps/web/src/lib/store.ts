import Dexie, { type Table } from 'dexie';
import { create } from 'zustand';
import { completed, newSession, type Session, type Movement } from './workout';

type Draft = Session & { revision?: string };

class LocalLog extends Dexie {
  drafts!: Table<Draft, string>;
  history!: Table<Session, string>;

  constructor() {
    super('gains-guide-local-v1');
    this.version(1).stores({ drafts: '', history: 'id,date' });
  }
}

type State = {
  draft?: Draft;
  history: Session[];
  error?: string;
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
  saving: false,
  async init() {
    if (db) return;
    db = new LocalLog();
    try {
      const draft = await db.drafts.get('current');
      const history = await db.history.orderBy('date').reverse().toArray();
      set({ draft: draft ?? newSession(), history });
    } catch {
      set({ draft: newSession(), error: storageError });
    }
  },
  update(movements) {
    const { draft, saving } = get();
    if (!draft || saving) return;
    const next = { ...draft, movements, revision: crypto.randomUUID() };
    set({ draft: next });
    void db.transaction('rw', db.drafts, async () => {
      await checkRevision(draft);
      await db.drafts.put(next, 'current');
    }).catch(error => set({ error: error.message === staleError ? staleError : storageError }));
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
        await db.history.add(record);
        await db.drafts.delete('current');
      });
      set(state => ({ history: [record, ...state.history], draft: newSession(), error: undefined }));
    } catch (error) {
      set({ error: error instanceof Error && error.message === staleError ? staleError : storageError });
    } finally {
      set({ saving: false });
    }
  },
}));
