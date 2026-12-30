import { useEffect, useRef, useState } from 'react';
import { Check, ChevronDown, ChevronRight, CloudDownload, CloudUpload, Dumbbell, LogOut,
  RefreshCw, ShieldCheck, Target, Utensils } from 'lucide-react';
import type { User } from '@supabase/supabase-js';
import type { DiaryData } from '@/lib/diary';
import { account, accountLabel, beginSocial, needsNaverNickname } from '@/lib/records-auth';
import { refreshRecords, useFeed } from '@/lib/records-sync';
import { setAutoSend, useAutoSend } from '@/lib/auto-send';
import { apiOrigin, localRecordsMode } from '@/lib/records-target';
import { compareRecords, describeRecord, localRecords, receiveRecord, sameContent, sendRecord,
  type RecordPair } from '@/lib/records';
import { useLog } from '@/lib/store';
import { Button } from './ui/button';
import { Sheet } from './nutrition/forms';
import { HealthTransfer } from './health-transfer';

const groups = [
  { kind: 'workout', label: '운동', Icon: Dumbbell },
  { kind: 'food', label: '식단', Icon: Utensils },
  { kind: 'goal', label: '섭취 목표', Icon: Target },
] as const;

function summary(rows: RecordPair[]) {
  const count = (state: RecordPair['state']) => rows.filter(r => r.state === state).length;
  const conflicts = count('conflict') + count('locked');
  if (!rows.length) return <span className="sync-empty">기록 없음</span>;
  return <span className="sync-counts">
    {conflicts > 0 && <span className="sync-conflict">확인 필요 {conflicts}건</span>}
    {count('upload') > 0 && <span className="sync-pending">미전송 {count('upload')}건</span>}
    {count('download') > 0 && <span className="sync-cloud">계정에만 {count('download')}건</span>}
    {count('matched') === rows.length && <span className="sync-ok"><Check size={16}/>동기화 완료</span>}
  </span>;
}

type Plan = { rows: RecordPair[]; upload: boolean };

export function AccountSync({ user, data }: { user: User; data: DiaryData }) {
  const { uid, checkedDate, rows, offline } = useFeed();
  const auto = useAutoSend();
  const enabled = auto.enabled && auto.uid === user.id;
  const history = useLog(s => s.history);
  const [detail, setDetail] = useState<'all' | RecordPair['kind']>();
  const [plan, review] = useState<Plan>();
  const [busy, setBusy] = useState(false);
  const [notice, report] = useState('');
  const [error, fail] = useState('');
  const active = useRef(true);
  useEffect(() => {
    active.current = true;
    return () => { active.current = false; };
  }, []);
  const ready = user.id === uid && checkedDate === data.date && !offline;
  const label = accountLabel(user);
  const pairs = ready ? compareRecords(localRecords(data, history), rows, data.date) : [];
  // Bulk sends are create-only. Replacing a record always requires an individual choice.
  const pending = pairs.filter(r => r.state === 'upload');
  const stale = plan?.rows.some(pair => {
    const current = pairs.find(r => r.key === pair.key);
    return !current || pair.state !== current.state || pair.here?.version !== current.here?.version ||
      pair.there?.version !== current.there?.version ||
      (pair.here && current.here && !sameContent(pair.here, current.here));
  });

  async function transfer({ rows: selected, upload }: Plan) {
    if (busy || !ready || stale) return;
    setBusy(true);
    review(undefined);
    report('');
    fail('');
    let done = 0;
    try {
      for (const row of selected) {
        const session = (await account().auth.getSession()).data.session;
        if (!active.current || session?.user.id !== user.id || useFeed.getState().uid !== user.id) return;
        if (upload) await sendRecord(row.here!, row.there?.version ?? 0);
        else await receiveRecord(row.there!, row.here?.version ?? 0);
        done++;
      }
      report(upload ? done + '건을 계정에 저장했어요.' : '이 브라우저에 저장했어요.');
    } catch (err) {
      const prefix = done ? done + '건 저장 후 중단됐어요. ' : '';
      fail(prefix + (err instanceof Error && err.message === 'erased'
        ? '계정에서 삭제한 기록은 다시 보낼 수 없어요. 새 기록을 작성해 주세요.'
        : err instanceof Error && err.message === 'conflict'
        ? '기록이 바뀌었어요. 두 기록을 다시 비교해 주세요.'
        : '전송을 확인할 수 없어요. 남은 기록을 확인해 주세요.'));
    } finally {
      if (useFeed.getState().uid === user.id) refreshRecords();
      setBusy(false);
    }
  }
  async function connectNickname() {
    if (busy || !needsNaverNickname(user)) return;
    setBusy(true);
    report('');
    fail('');
    const message = await beginSocial('custom:naver', true);
    if (active.current) {
      fail(message);
      setBusy(false);
    }
  }
  async function logout() {
    setBusy(true);
    try {
      const result = await account().auth.signOut({ scope: 'local' });
      if (result.error) throw result.error;
    } catch {
      fail('로그아웃하지 못했어요. 연결 상태를 확인해 주세요.');
    } finally {
      setBusy(false);
    }
  }

  return <section className="panel account sync-panel" aria-label="내 계정">
    <div className="account-user">
      <span className="user-avatar" aria-hidden>{Array.from(label)[0].toUpperCase()}</span>
      <div>
        <small>{localRecordsMode ? '테스트 계정' : '내 계정'}</small>
        <b>{label}</b>
        {needsNaverNickname(user) && <button type="button" disabled={busy}
          className="mt-1 block text-xs font-semibold text-primary underline underline-offset-2"
          onClick={connectNickname}>네이버 별명 연결</button>}
      </div>
      <button type="button" onClick={logout} disabled={busy} aria-label="로그아웃" title="로그아웃">
        <LogOut size={17}/><span>로그아웃</span>
      </button>
    </div>
    <div className="sync-heading">
      <h2>기록 동기화</h2>
      <button type="button" aria-label="동기화 상태 새로고침" title="새로고침" disabled={busy || (!ready && !offline)}
        onClick={() => { report(''); fail(''); refreshRecords(); }}>
        <RefreshCw size={16} className={busy || (!ready && !offline) ? 'animate-spin' : ''}/>
      </button>
    </div>
    <div className="my-3 rounded-xl bg-mint p-3">
      <div className="flex items-center justify-between gap-2">
        <strong>새 기록 자동 전송</strong>
        <button type="button" role="switch" aria-label="새 기록 자동 전송" aria-checked={enabled}
          className="inline-flex min-h-11 items-center" disabled={uid !== user.id}
          onClick={() => setAutoSend(user.id, !enabled)}>
          <span className={'flex w-12 rounded-full p-1 ' + (enabled ? 'justify-end bg-primary' : 'justify-start bg-slate-500')}>
            <span className="size-5 rounded-full bg-white" />
          </span>
        </button>
      </div>
      <p className="hint">켜면 이 탭에서 새로 저장하는 근력 운동·식사·섭취 목표만 보냅니다. 새로고침하거나 로그아웃하면 꺼집니다.</p>
      {auto.message && <p role="status" className="mt-2">{auto.message}</p>}
    </div>
    <div className="sync-rows">
      {groups.map(({ kind, label, Icon }) => {
        const items = pairs.filter(r => r.kind === kind);
        const open = detail === 'all' || detail === kind;
        return <div key={kind}>
          <button className="sync-category" type="button" disabled={busy || !items.length}
            aria-expanded={open && items.length > 0}
            onClick={() => setDetail(open ? undefined : kind)}>
            <span className={'category-icon ' + kind}><Icon size={19}/></span>
            <strong>{label}</strong>
            {ready ? summary(items) : <span className="sync-empty">{offline ? '연결 대기' : '확인 중'}</span>}
            <ChevronRight className="sync-arrow" size={16} visibility={items.length ? 'visible' : 'hidden'}/>
          </button>
          {open && items.map(pair => <div className="sync-record" key={pair.key}>
            {pair.state === 'matched' ? <>
              <p>{describeRecord(pair.here!)}</p>
              <small>{kind === 'workout' ? '양쪽에 저장된 운동입니다.' : '양쪽 기록이 일치해요.'}</small>
            </> : <>
              {pair.here && <p><b>브라우저</b>{describeRecord(pair.here)}</p>}
              {pair.there && <p><b>계정</b>{describeRecord(pair.there)}</p>}
              {pair.state === 'locked' ? <small>두 운동의 내용이 달라요. 기존 운동은 덮어쓸 수 없어요.</small> :
                <div className="sync-actions">
                  {pair.here && <Button variant="outline" disabled={busy} onClick={() => review({ rows: [pair], upload: true })}>
                    <CloudUpload/>계정에 보내기
                  </Button>}
                  {pair.there && <Button variant="outline" disabled={busy} onClick={() => review({ rows: [pair], upload: false })}>
                    <CloudDownload/>가져오기
                  </Button>}
                </div>}
            </>}
          </div>)}
        </div>;
      })}
    </div>
    {pending.length > 0 && <Button disabled={busy} className="w-full sync-submit"
      onClick={() => review({ rows: pending, upload: true })}>
      <CloudUpload/>{busy ? '전송 중…' : pending.length + '건 계정에 보내기'}
    </Button>}
    {offline && <p role="alert">연결을 기다리고 있어요. 잠시 후 다시 확인할게요.</p>}
    {error && <p role="alert">{error}</p>}
    {notice && <p role="status">{notice}</p>}
    {!localRecordsMode && !apiOrigin && uid === user.id &&
      <HealthTransfer uid={uid} label={label} date={data.date} busy={busy} setBusy={setBusy}/>}
    <div className="sync-footer">
      {ready && pairs.length > 0 && <button type="button" disabled={busy}
        aria-expanded={detail === 'all'} onClick={() => setDetail(detail === 'all' ? undefined : 'all')}>
        {detail === 'all' ? '비교 닫기' : '기록 비교'}<ChevronDown size={15}/>
      </button>}
      <details>
        <summary><ShieldCheck size={16}/>개인정보 안내</summary>
        <p>웹에서 신체 측정·하루 활동·유산소 기록은 동의한 경우에만 한 번 보냅니다. 앱에서 전체 기록 자동 연동을 켜면 기존 기록과 새 기록이 계정에 저장돼요. 직접 가져온 기록은 로그아웃 후에도 이 기기에 남아요. 내 데이터에서 사본을 내려받거나 삭제할 수 있어요.</p>
        <a href="/privacy.html" target="_blank" rel="noopener noreferrer" className="underline">개인정보 처리방침</a>
      </details>
    </div>
    {plan && <Sheet title={plan.upload ? '계정에 보내기' : '브라우저로 가져오기'} close={() => review(undefined)}>
      <div className="sync-review">
        <b>{label}</b>
        <ul>{plan.rows.map(pair => <li key={pair.key}>
          <small>{pair.kind === 'goal' ? '모든 날짜에 적용' : data.date}</small>
          {describeRecord(plan.upload ? pair.here! : pair.there!)}
        </li>)}</ul>
        {plan.rows.some(pair => pair.state === 'conflict') &&
          <p>기존 {plan.upload ? '계정' : '브라우저'} 기록을 위 내용으로 바꿉니다.</p>}
        {!plan.upload && <p>가져온 기록은 로그아웃 후에도 이 브라우저에 남아요.</p>}
        {stale && <p role="alert">기록이 변경됐거나 연결이 끊겼어요. 닫고 다시 확인해 주세요.</p>}
        <div className="sync-actions">
          <Button variant="outline" onClick={() => review(undefined)}>취소</Button>
          <Button disabled={busy || stale} onClick={() => transfer(plan)}>
            {plan.upload ? plan.rows.length + '건 보내기' : '가져오기'}
          </Button>
        </div>
      </div>
    </Sheet>}
  </section>;
}
