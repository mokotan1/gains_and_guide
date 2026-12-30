import { useEffect, useRef, useState } from 'react';
import { CloudUpload } from 'lucide-react';
import { browserArchive } from '@/lib/browser-archive';
import { healthRows, type HealthRow } from '@/lib/health-view';
import { account, guardRecordRequest } from '@/lib/records-auth';
import { refreshRecords, useFeed } from '@/lib/records-sync';
import { Sheet } from './nutrition/forms';
import { Button } from './ui/button';

function record(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === 'object' && !Array.isArray(value);
}

// Project only fields covered by the consent sheet. Never send local revisions,
// meal completion flags, location data or unrelated fields from the archive.
async function browserHealth() {
  const { bodies, days, cardio } = await browserArchive();
  const rows: unknown[] = [];
  function add(kind: HealthRow['kind'], row: Record<string, unknown>, fields: string[]) {
    const source = kind === 'activity' ? row.activity : row;
    if (!record(source)) return;
    const data = Object.fromEntries(fields.filter(k => Object.hasOwn(source, k)).map(k => [k, source[k]]));
    const id = kind === 'cardio' ? row.id : row.date;
    if (!Object.keys(data).length || typeof id !== 'string' || id.length > 128) return;
    rows.push({ kind, id, date: row.date, data, version: 1 });
  }
  for (const row of bodies) {
    if (!record(row)) continue;
    const extra = row.kind === 'heightWeight' ? ['height', 'age', 'sex']
      : row.kind === 'weightOnly' ? [] : ['value'];
    add('body', row, ['kind', 'weight', 'muscle', ...extra]);
  }
  for (const row of days) {
    if (record(row)) add('activity', row, ['steps', 'life', 'exercise', 'sleep', 'water',
      'caffeine', 'alcohol', 'fatigue', 'soreness', 'fastingWeight']);
  }
  for (const row of cardio) {
    if (record(row)) add('cardio', row, ['activity', 'course', 'minutes', 'distance', 'heartRate', 'rpe']);
  }
  return healthRows(rows);
}

function counts(rows: HealthRow[]) {
  const total = { body: 0, activity: 0, cardio: 0 };
  for (const row of rows) total[row.kind]++;
  return `신체 측정 ${total.body}건 · 하루 활동 ${total.activity}건 · 유산소 ${total.cardio}건`;
}

type Review = { rows: HealthRow[]; check: (status?: number) => void; revision: number };

export function HealthTransfer({ uid, label, date, busy, setBusy }: {
  uid: string; label: string; date: string; busy: boolean; setBusy: (value: boolean) => void;
}) {
  const { health, checkedDate, offline, revision } = useFeed();
  const [review, setReview] = useState<Review>();
  const [consent, setConsent] = useState(false);
  const [message, report] = useState('');
  const [error, fail] = useState('');
  const active = useRef(true);
  useEffect(() => {
    active.current = true;
    return () => { active.current = false; };
  }, []);
  const ready = !offline && checkedDate === date;
  const stale = !ready || review?.revision !== revision;

  function current() {
    const feed = useFeed.getState();
    return active.current && feed.uid === uid && feed.revision === revision &&
      !feed.offline && feed.checkedDate === date;
  }

  async function prepare() {
    if (busy || !current()) return;
    setBusy(true);
    setConsent(false);
    report('브라우저 기록 확인 중…');
    fail('');
    try {
      const check = guardRecordRequest();
      const rows = await browserHealth();
      check();
      if (!current()) throw Error('stale');
      report(rows.length ? '' : '이 브라우저에 보낼 수 있는 건강 기록이 없어요.');
      if (rows.length) setReview({ rows, check, revision });
    } catch {
      report('');
      fail('건강 기록을 확인하지 못했어요. 로그인과 브라우저 저장 권한을 확인해 주세요.');
    } finally {
      setBusy(false);
    }
  }

  async function send() {
    if (!review || !consent || stale || busy || !current()) return;
    const { rows, check } = review;
    setReview(undefined);
    setConsent(false);
    setBusy(true);
    let saved = 0, skipped = 0;
    const progress = () => report(`건강 기록 전송 중… ${saved + skipped}/${rows.length}건`);
    progress();
    try {
      check();
      if (JSON.stringify(await browserHealth()) !== JSON.stringify(rows)) {
        report('');
        fail('브라우저 기록이 바뀌었어요. 보낼 기록을 다시 확인해 주세요.');
        return;
      }
      for (const { kind, id, date, data } of rows) {
        const { data: { session } } = await account().auth.getSession();
        check();
        if (!current() || session?.user.id !== uid) throw Error('login');
        const result = await account().rpc('save_health_record_v1', { p_input: {
          account_id: uid, consent: true, kind, id, date, data, expected_version: 0,
        } }).abortSignal(AbortSignal.timeout(20000));
        check(result.status);
        if (!current()) throw Error('stale');
        if (result.error?.code === 'PT409') skipped++;
        else if (result.error || result.data?.version !== 1) throw Error('save');
        else saved++;
        progress();
      }
      report(`건강 기록 ${saved}건 저장 · 기존 또는 삭제된 기록 ${skipped}건 건너뜀`);
    } catch {
      report('');
      fail(`저장 ${saved}건, 건너뜀 ${skipped}건 확인 후 중단됐어요. 다시 보내도 기존 기록은 유지돼요.`);
    } finally {
      setBusy(false);
      if (current()) refreshRecords();
    }
  }

  return <div className="mt-4 grid gap-2">
    <strong>계정 건강 기록</strong>
    {ready && <p className="hint">{counts(health)}</p>}
    <Button variant="outline" disabled={!ready || busy} onClick={prepare}>
      <CloudUpload/>건강 기록 보내기
    </Button>
    {message && <p role="status">{message}</p>}
    {error && <p role="alert">{error}</p>}
    {review && <Sheet title="건강 기록 보내기" close={() => setReview(undefined)}>
      <div className="sync-review">
        <div><small>받는 계정</small><b>{label}</b></div>
        <div><small>이 브라우저의 전체 기간</small><b>{counts(review.rows)}</b></div>
        <ul>
          <li>신체 측정에는 체중, 골격근량, 체지방률, 제지방량, 기초대사량 또는 계산에 사용한 키·나이·성별이 포함돼요.</li>
          <li>하루 활동에는 걸음 수, 활동 열량, 공복 체중, 수면, 물·카페인·알코올 섭취량, 피로와 근육통이 포함돼요.</li>
          <li>유산소는 종목, 코스명, 시간, 거리, 강도와 평균 심박을 보내요. GPS 좌표는 제외해요.</li>
        </ul>
        <p>기록 날짜와 함께 한 번만 보냅니다. 기존 기록은 유지하며, 전송한 기록은 내 데이터에서 삭제할 수 있어요.</p>
        <label className="flex min-h-11 items-center gap-3">
          <input type="checkbox" className="size-5 shrink-0" checked={consent}
            onChange={e => setConsent(e.target.checked)}/>
          본인 기록과 계정임을 확인했고 건강 기록 전송에 동의합니다.
        </label>
        {stale && <p role="alert">연결 상태가 바뀌었어요. 닫고 다시 확인해 주세요.</p>}
        <div className="sync-actions">
          <Button variant="outline" onClick={() => setReview(undefined)}>취소</Button>
          <Button disabled={!consent || stale || busy} onClick={send}>{review.rows.length}건 보내기</Button>
        </div>
      </div>
    </Sheet>}
  </div>;
}
