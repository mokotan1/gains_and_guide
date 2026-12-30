import { recordsDatabaseName } from './records-target';
import { currentDraftKey } from './workout';

type Archive = Record<string, unknown[]>;
const databases = [
  ['gains-guide-local-v1', ['history', 'drafts']],
  ['gains-guide-diary-v1', ['entries', 'days', 'prefs', 'products', 'bodies', 'favorites']],
  ['gains-guide-cardio-v1', ['records']],
] as const;

// Never open an auth store. Strip credential fields even in old, nested local rows.
const credential = /^(?:(?:access|refresh|provider|providerrefresh|id|auth)?token|password|secret|clientsecret|authorization|apikey|servicekey|servicerolekey|codeverifier|cookie|session|jwt)$/i;

function clean(row: unknown) {
  return JSON.parse(JSON.stringify(row, (name, value) =>
    credential.test(name.replace(/[_\s-]/g, '')) ? undefined : value));
}

function readDatabase(name: string, stores: readonly string[], draftKey: string): Promise<Archive> {
  const result: Archive = {};
  const label = (store: string) => store === 'records' ? 'cardio' : store;
  for (const store of stores) result[label(store)] = [];
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(recordsDatabaseName(name));
    let absent = false;
    let blocked = false;
    request.onblocked = () => {
      blocked = true;
      reject(Error('다른 탭에서 저장소를 사용 중이에요. 탭을 닫고 다시 시도하세요.'));
    };
    // Abort creation on a device where this feature has never been used.
    request.onupgradeneeded = event => {
      absent = event.oldVersion === 0;
      request.transaction!.abort();
    };
    request.onerror = () => {
      if (absent && request.error?.name === 'AbortError') resolve(result);
      else reject(request.error);
    };
    request.onsuccess = () => {
      const db = request.result;
      try {
        if (blocked) return;
        // One snapshot per database. Missing required stores fail the whole download.
        const tx = db.transaction([...stores], 'readonly');
        tx.onabort = () => reject(tx.error ?? Error('기록 읽기가 중단됐어요.'));
        tx.oncomplete = () => resolve(result);
        for (const store of stores) {
          const cursor = tx.objectStore(store).openCursor();
          cursor.onsuccess = () => {
            const entry = cursor.result;
            if (!entry) return;
            if (store === 'drafts' && typeof entry.key === 'string' &&
                (entry.key === 'current' || entry.key.startsWith('current:')) && entry.key !== draftKey) {
              entry.continue();
              return;
            }
            const row = clean(entry.value);
            if (store === 'drafts') row.draftType = entry.key === draftKey ? 'current' : 'plan';
            result[label(store)].push(row);
            entry.continue();
          };
        }
      } catch (error) {
        reject(error);
      } finally {
        // close() waits for pending transactions, without blocking future upgrades.
        db.close();
      }
    };
  });
}

export async function browserArchive(uid?: string): Promise<Record<string, unknown[]>> {
  const snapshots = await Promise.all(databases.map(([name, stores]) => readDatabase(name, stores, currentDraftKey(uid))));
  return Object.assign({}, ...snapshots);
}
