import { useEffect, useRef } from 'react';
import { create } from 'zustand';
import { account, forgetClosedAccount, guardRecordRequest } from './records-auth';
import { apiOrigin, localRecordsMode, previewMode } from './records-target';
import { dayKey, shiftDay } from './nutrition';
import { readAccount, toSession, validRecord, type Transfer } from './records';
import { legacyWorkouts } from './legacy-workouts';
import type { DiaryData } from './diary';
import type { Session } from './workout';

type Feed = {
  uid?: string; rows: Transfer[]; legacy?: Session[]; message: string;
  checkedDate?: string; offline: boolean; revision: number;
};
export const useFeed = create<Feed>(() => ({ rows: [], message: '', offline: false, revision: 0 }));

export function refreshRecords() {
  useFeed.setState(s => ({ checkedDate: undefined, offline: false, revision: s.revision + 1 }));
}

const changeChannel = 'gg-records-removed-v1';

function clearAccountView(uid: string, closed: boolean) {
  if (!uid || useFeed.getState().uid !== uid) return;
  useFeed.setState(s => ({
    uid: closed ? undefined : uid, rows: [], legacy: [], checkedDate: undefined, message: '',
    offline: false, revision: s.revision + 1,
  }));
  if (closed) forgetClosedAccount();
}

export function accountDataRemoved(uid: string, closed: boolean) {
  clearAccountView(uid, closed);
  try {
    const channel = new BroadcastChannel(changeChannel);
    channel.postMessage({uid,closed});
    channel.close();
  } catch { /* The active document is already cleared. */ }
}

// Keep automatic copies in memory only. A logout removes the entire projection,
// leaving the original diary, manual imports and unfinished workout untouched.
export function replaceDay(rows: Transfer[], incoming: Transfer[], date: string) {
  const next = rows.filter(r => r.date !== date && r.kind !== 'goal');
  const goal = rows.find(r => r.kind === 'goal');
  const fresh = incoming.find(r => r.kind === 'goal');
  if (goal && (!fresh || goal.version > fresh.version)) next.push(goal);
  else if (fresh) next.push(fresh);
  return next.concat(incoming.filter(r => r.kind !== 'goal'));
}

export function withAccountWorkouts(local: Session[], rows: Transfer[], legacy: Session[] = []) {
  const ids = new Set(local.map(s => s.id));
  const extra = rows.flatMap(r => r.kind === 'workout' && !ids.has(r.id) ? [toSession(r)] : []);
  extra.push(...legacy.filter(s => !ids.has(s.id)));
  if (!extra.length) return local;
  return [...local, ...extra].sort((a,b) => b.date.localeCompare(a.date));
}

export function withAccountDiary(data: DiaryData, rows: Transfer[]): DiaryData {
  const ids = new Set(data.entries.map(e => e.id));
  const min = shiftDay(data.date, -6);
  const entries = rows.flatMap(r => r.kind === 'food' && !ids.has(r.id) &&
    r.date >= min && r.date <= data.date
      ? [{ ...r.data, id: r.id, date: r.date, created: 0, version: -1 }] : []);
  const goal = rows.find(r => r.kind === 'goal');
  return { ...data, entries: [...data.entries, ...entries],
    prefs: !data.prefs.version && goal ? { settings: goal.data, version: 0 } : data.prefs };
}

async function readHistory(uid: string) {
  const check = guardRecordRequest();
  const { data, error, status } = await account()
    .rpc('export_account_records_v1', { p_input: { account_id: uid } })
    .abortSignal(AbortSignal.timeout(30000));
  check(status);
  if (error || data?.account_id !== uid || !Array.isArray(data.records) || !Array.isArray(data.legacy))
    throw Error('history');
  const rows = (data.records as Transfer[]).filter(row =>
    typeof row?.date === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(row.date) && validRecord(row, row.date));
  return { rows, legacy: data.legacy as unknown[] };
}

export function useRecordsFeed(selected?: string) {
  const uid = useFeed(s => s.uid);
  const revision = useFeed(s => s.revision);
  const weekCheck = useRef({ uid, focus: '', time: 0 });
  const historyCheck = useRef<{ next: number; legacy: unknown[] }>({ next: 0, legacy: [] });
  useEffect(() => {
    historyCheck.current = { next: 0, legacy: [] };
  }, [uid, revision]);
  useEffect(() => {
    if (previewMode) return;
    if (typeof BroadcastChannel === 'undefined') return;
    const channel = new BroadcastChannel(changeChannel);
    channel.onmessage = e => clearAccountView(e.data?.uid,e.data?.closed === true);
    return () => channel.close();
  }, []);
  useEffect(() => {
    if (previewMode) return;
    const { data: { subscription } } = account().auth.onAuthStateChange((_, session) => {
      const id = session?.user.id;
      if (useFeed.getState().uid !== id) {
        weekCheck.current = { uid: id, focus: '', time: 0 };
        useFeed.setState(s => ({ uid: id, rows: [], legacy: [], revision: s.revision + 1,
          checkedDate: undefined, offline: false, message: id ? '계정 기록 확인 중' : '' }));
      }
    });
    return () => subscription.unsubscribe();
  }, []);
  useEffect(() => {
    if (previewMode || !uid) return;
    let stopped = false, running = false;
    const active = () => !stopped && useFeed.getState().uid === uid && useFeed.getState().revision === revision;
    async function refresh() {
      if (!active() || running || document.hidden) return;
      running = true;
      try {
        const today = dayKey();
        const focus = selected ?? today;
        const history = historyCheck.current;
        if (!localRecordsMode && !apiOrigin && Date.now() >= history.next) {
          try {
            const snapshot = await readHistory(uid!);
            if (!active()) return;
            const legacy = legacyWorkouts(snapshot.legacy, snapshot.rows);
            history.legacy = snapshot.legacy;
            history.next = Date.now() + 120000;
            weekCheck.current = { uid, focus, time: Date.now() };
            useFeed.setState({ rows: snapshot.rows, legacy, message: '계정 기록 연결됨',
              checkedDate: focus, offline: false });
            return;
          } catch {
            if (!active()) return;
            // Older servers can still provide the selected day and week.
            history.next = Date.now() + 120000;
          }
        }
        const dates = new Set([focus, today]);
        const last = weekCheck.current;
        const week = !useFeed.getState().checkedDate || last.uid !== uid || last.focus !== focus || Date.now() - last.time >= 120000;
        if (week) for (let i = 1; i <= 6; i++) dates.add(shiftDay(focus, -i));
        for (const date of dates) {
          if (!active() || document.hidden) return;
          const incoming = await readAccount(date);
          if (!active()) return;
          useFeed.setState(s => {
            const rows = replaceDay(s.rows, incoming, date);
            // A current-format set can arrive after its legacy counterpart.
            const legacy = history.legacy.length ? legacyWorkouts(history.legacy, rows) : s.legacy;
            return { rows, legacy, message: '계정 기록 연결됨',
              checkedDate: date === focus ? date : s.checkedDate, offline: false };
          });
        }
        if (week) weekCheck.current = { uid, focus, time: Date.now() };
      } catch {
        if (active()) useFeed.setState({ message: '연결 대기 · 자동 재시도', offline: true });
      } finally { running = false; }
    }
    void refresh();
    const timer = window.setInterval(refresh, 15000);
    window.addEventListener('online', refresh);
    document.addEventListener('visibilitychange', refresh);
    return () => {
      stopped = true;
      window.clearInterval(timer);
      window.removeEventListener('online', refresh);
      document.removeEventListener('visibilitychange', refresh);
    };
  }, [uid, selected, revision]);
}
