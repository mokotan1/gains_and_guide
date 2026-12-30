import { recordsDatabaseName } from './records-target';
import { useLog } from './store';

const stores = [
  ['gains-guide-local-v1', ['history', 'drafts']],
  ['gains-guide-diary-v1', ['entries', 'days', 'prefs', 'products', 'bodies', 'favorites']],
  ['gains-guide-cardio-v1', ['records']],
] as const;

// No deleteDatabase: blocked deletion requests cannot be cancelled, and might
// otherwise remove records added long after an error was reported.
function openExisting(name: string): Promise<IDBDatabase | null> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(recordsDatabaseName(name));
    let missing = false;
    let stopped = false;
    const fail = () => {
      stopped = true;
      clearTimeout(timer);
      reject(Error('저장소를 열 수 없어요. 다른 탭을 닫고 다시 시도하세요.'));
    };
    const timer = setTimeout(fail, 8000);
    request.onblocked = fail;
    request.onupgradeneeded = event => {
      missing = event.oldVersion === 0;
      request.transaction!.abort();
    };
    request.onerror = () => {
      clearTimeout(timer);
      if (missing && request.error?.name === 'AbortError') resolve(null);
      else fail();
    };
    request.onsuccess = () => {
      clearTimeout(timer);
      if (stopped) request.result.close();
      else resolve(request.result);
    };
  });
}

const marker = recordsDatabaseName('gains-guide-local-clear-v1');
let lastSeen: string | null;

// Session/token storage is deliberately untouched. Reload discards open editors
// and stale in-memory snapshots, including a BFCache tab on its next pageshow.
export function observeDeviceClear() {
  try { lastSeen = localStorage.getItem(marker); } catch { /* Broadcast only */ }
  const reload = () => window.location.reload();
  const check = () => {
    try {
      const latest = localStorage.getItem(marker);
      if (latest && latest !== lastSeen) reload();
    } catch { /* Broadcast only */ }
  };
  const listen = (event: StorageEvent) => { if (event.key === marker) check(); };
  const channel = typeof BroadcastChannel === 'undefined' ? null : new BroadcastChannel(marker);
  if (channel) channel.onmessage = event => { if (event.data !== lastSeen) reload(); };
  window.addEventListener('storage', listen);
  window.addEventListener('pageshow', check);
  document.addEventListener('visibilitychange', check);
  return () => {
    window.removeEventListener('storage', listen);
    window.removeEventListener('pageshow', check);
    document.removeEventListener('visibilitychange', check);
    channel?.close();
  };
}

function notifyTabs() {
  lastSeen = crypto.randomUUID();
  try { localStorage.setItem(marker, lastSeen); } catch { /* Broadcast only */ }
  try {
    const channel = new BroadcastChannel(marker);
    channel.postMessage(lastSeen);
    channel.close();
  } catch { /* Storage event only */ }
}

export async function clearDevice(): Promise<void> {
  const available: { db: IDBDatabase; names: readonly string[] }[] = [];
  try {
    for (const [name, names] of stores) {
      const db = await openExisting(name);
      if (!db) continue;
      available.push({ db, names });
      if (names.some(key => !db.objectStoreNames.contains(key))) {
        throw Error('저장소 구성이 달라 삭제하지 않았어요. 페이지를 새로고침하세요.');
      }
    }
    const { pendingWrites, saving } = useLog.getState();
    if (pendingWrites || saving) throw Error('운동 기록 저장이 끝난 뒤 다시 시도하세요.');

    // IndexedDB only guarantees atomicity within one database. Wait for all
    // commits before reporting success, even when a sibling transaction fails.
    const results = await Promise.allSettled(available.map(({ db, names }) =>
      new Promise<void>((resolve, reject) => {
        const tx = db.transaction([...names], 'readwrite');
        tx.oncomplete = () => resolve();
        tx.onabort = () => reject(tx.error ?? Error('삭제 중단'));
        try {
          for (const key of names) tx.objectStore(key).clear();
        } catch {
          tx.abort();
        }
      })));
    const timerPrefix = recordsDatabaseName('gains-guide.rest-timer.v1') + ':';
    try {
      for (const key of Object.keys(localStorage)) {
        if (key.startsWith(timerPrefix)) localStorage.removeItem(key);
      }
    } catch {
      notifyTabs();
      throw Error('타이머 기록을 지우지 못했어요. 브라우저 저장소 권한을 확인하세요.');
    }
    if (results.some(item => item.status === 'fulfilled')) notifyTabs();
    if (results.some(item => item.status === 'rejected')) {
      throw Error('일부 기록이 남아 있을 수 있어요. 새로고침한 후 다시 삭제하세요.');
    }
  } finally {
    for (const { db } of available) db.close();
  }
}
