import { create } from 'zustand';
import { account, guardRecordRequest } from './records-auth';
import { recordKey, sameContent, sendRecord, validRecord, type Transfer } from './records';
import { refreshRecords, useFeed } from './records-sync';

type AutoSend = { uid?: string; enabled: boolean; message: string };
const off: AutoSend = { uid: undefined, enabled: false, message: '' };
export const useAutoSend = create<AutoSend>(() => off);

// Consent is local to this login and tab. Never scan IndexedDB for candidates.
type Consent = {
  uid: string;
  check: () => void;
  unsubscribe: () => void;
  pending: Set<string>;
};
let consent: Consent | undefined;

function disable() {
  consent?.unsubscribe();
  consent = undefined;
  useAutoSend.setState(off);
}

export function setAutoSend(uid: string, enabled: boolean) {
  if (!uid || useFeed.getState().uid !== uid) return;
  disable();
  if (!enabled) return;
  try {
    const check = guardRecordRequest();
    const unsubscribe = useFeed.subscribe((current, prior) => {
      // A deletion clears the projection and advances its revision. A normal
      // refresh advances the revision but retains the previous rows.
      if (current.uid !== uid || (current.revision !== prior.revision &&
          current.rows !== prior.rows && !current.rows.length)) disable();
    });
    consent = { uid, check, unsubscribe, pending: new Set() };
    useAutoSend.setState({ uid, enabled: true, message: '' });
  } catch {
    useAutoSend.setState({ message: '다시 로그인한 뒤 자동 전송을 켜 주세요.' });
  }
}

// Capture before the local transaction. Only invoke after a successful commit,
// never on an import, calendar event, deletion, or background snapshot.
export function captureAutoSend(): (row: Transfer, previous?: Transfer) => void {
  const grant = consent;
  if (!grant || grant.uid !== useFeed.getState().uid) return () => {};
  let consumed = false;
  return (row, previous) => {
    if (consumed || grant !== consent) return;
    consumed = true;
    void upload(grant, row, previous);
  };
}

async function upload(grant: Consent, row: Transfer, previous?: Transfer) {
  const active = () => consent === grant && useFeed.getState().uid === grant.uid;
  const report = (message: string) => {
    if (active()) useAutoSend.setState({ message });
  };
  const key = recordKey(row);
  if (row.kind !== 'goal' && (previous || row.version > 1)) return;
  if (grant.pending.has(key)) {
    report('같은 항목을 전송 중이에요. 저장 후 두 기록을 비교해 주세요.');
    return;
  }
  grant.pending.add(key);
  try {
    grant.check();
    if (!validRecord({ ...row, version: 1 }, row.date)) throw Error('invalid');
    if (previous && sameContent(row, previous)) return;
    const { data: { session } } = await account().auth.getSession();
    if (!active()) return;
    grant.check();
    if (session?.user.id !== grant.uid) throw Error('login');
    const remote = useFeed.getState().rows.find(item => recordKey(item) === key);
    if (remote && sameContent(remote, row)) return;
    // Never overwrite workouts or meals. A goal update must match the last
    // local value and pass the server's optimistic version check.
    if (remote && !(row.kind === 'goal' && previous && sameContent(remote, previous))) {
      throw Error('conflict');
    }
    report('계정에 전송 중…');
    await sendRecord(row, remote?.version ?? 0);
    if (!active()) return;
    grant.check();
    report('새 기록을 계정에 저장했어요.');
    refreshRecords();
  } catch (error) {
    if (!active()) return;
    const code = error instanceof Error ? error.message : '';
    if (code === 'login') {
      disable();
      return;
    }
    report(code === 'erased' ? '계정에서 삭제한 기록은 다시 전송할 수 없어요.'
      : code === 'conflict' ? '계정 기록과 달라 자동 전송하지 않았어요. 두 기록을 비교해 주세요.'
      : '브라우저에 저장했어요. 전송 상태를 확인하고 필요하면 직접 보내 주세요.');
    if (code === 'conflict') refreshRecords();
  } finally {
    grant.pending.delete(key);
  }
}
