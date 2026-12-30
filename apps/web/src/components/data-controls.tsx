import { useState } from 'react';
import { Database } from 'lucide-react';
import { archiveCsv } from '@/lib/archive-csv';
import { browserArchive } from '@/lib/browser-archive';
import { clearDevice } from '@/lib/clear-device';
import { account, guardRecordRequest } from '@/lib/records-auth';
import { describeRecord, validRecord, type Transfer } from '@/lib/records';
import { accountDataRemoved, useFeed } from '@/lib/records-sync';
import { apiOrigin, previewMode } from '@/lib/records-target';
import { healthRows, type HealthRow } from '@/lib/health-view';
import { Sheet } from './nutrition/forms';
import { Button } from './ui/button';

type Action = 'device' | 'single' | 'all' | 'close';
const actions = {
  device: ['브라우저 기록 삭제', '기기 삭제', '진행 중인 운동과 계획, 식단, 신체 정보 등 이 브라우저의 모든 기록을 지웁니다. 계정 기록은 유지됩니다.'],
  single: ['기록 선택 삭제', '기록 삭제', '선택한 계정 기록 한 건을 지웁니다.'],
  all: ['계정 기록 전체 삭제', '기록 삭제', '이전 앱에서 보낸 운동을 포함해 계정의 모든 기록을 지웁니다. 로그인 계정은 유지됩니다.'],
  close: ['회원 탈퇴', '회원 탈퇴', '로그인 계정과 서버에 저장된 모든 기록을 영구 삭제하고 로그아웃합니다.'],
} as const;

async function request(uid: string, name: string, fields = {}) {
  const check = guardRecordRequest();
  const { data: { session } } = await account().auth.getSession();
  check();
  if (!uid || session?.user.id !== uid || uid !== useFeed.getState().uid) throw Error('login');
  const { data, status, error } = await account().rpc(name, {
    p_input: { account_id: uid, ...fields },
  }).abortSignal(AbortSignal.timeout(30000));
  check(status);
  if (uid !== useFeed.getState().uid) throw Error('login');
  if (error) throw Error(error.message);
  return data;
}

async function snapshot(uid: string) {
  const result = await request(uid, 'export_account_records_v1');
  if (result?.account_id !== uid) throw Error('login');
  const { records, legacy, metrics, timings } = result;
  if (![records, legacy, metrics, timings].every(Array.isArray)) throw Error('incomplete');
  if (result.health !== undefined && !Array.isArray(result.health)) throw Error('incomplete');
  return { records: records as Transfer[], legacy, metrics, timings,
    ...(result.health && { health: result.health as unknown[] }) };
}

function description(row: Transfer | HealthRow) {
  if (row.kind === 'activity') return '하루 활동';
  if (row.kind === 'body') return '신체 측정';
  if (row.kind === 'cardio') return '유산소 · ' + row.data.activity;
  return describeRecord(row as Transfer);
}

async function download(uid: string, format: 'json' | 'csv') {
  const activeUid = useFeed.getState().uid;
  const data = uid ? { account: await snapshot(uid) } : { browser: await browserArchive(activeUid) };
  if (activeUid !== useFeed.getState().uid) throw Error('login');
  const now = new Date().toISOString();
  const body = format === 'csv' ? archiveCsv(data) : JSON.stringify({
    schema_version: 1, exported_at: now, time_zone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    source: uid ? 'account' : 'browser', account_id: uid || undefined,
    units: { weight: 'kg', height: 'cm', energy: 'kcal', distance: 'km', rest_seconds: 's' },
    ...data,
  }, null, 2);
  const link = document.createElement('a');
  link.download = 'gains-guide-' + (uid ? 'account-' : 'browser-') + now.slice(0, 10) + '.' + format;
  link.href = URL.createObjectURL(new Blob([body], {
    type: format === 'csv' ? 'text/csv;charset=utf-8' : 'application/json',
  }));
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 30000);
}

function Controls({ uid }: { uid: string }) {
  const [open, show] = useState(false);
  const [action, select] = useState<Action>();
  const [phrase, type] = useState('');
  const [message, notify] = useState('');
  const [busy, wait] = useState(false);
  const [rows, list] = useState<Array<Transfer | HealthRow>>([]);
  const [index, choose] = useState('');
  const selected = index === '' ? undefined : rows[Number(index)];

  function reset(next?: Action) {
    select(next);
    list([]);
    choose('');
    type('');
    notify('');
  }

  async function run(task: () => Promise<void>) {
    if (busy) return;
    wait(true);
    notify('');
    try {
      await task();
    } catch (e) {
      const code = e instanceof Error ? e.message : '';
      type('');
      if (code === 'version_conflict') reset();
      notify(code === 'recent_login_required' || code === 'login'
        ? '로그아웃 후 다시 로그인하고 15분 안에 시도하세요.'
        : code === 'version_conflict' ? '기록이 변경됐어요. 다시 선택하세요.'
        : action === 'device' ? '저장 중이거나 일부 기록이 남아 있을 수 있어요. 다른 탭을 닫고 새로고침해 확인하세요.'
        : '처리 결과를 확인할 수 없어요. 새로고침 후 계정과 기록을 확인하세요.');
    } finally {
      wait(false);
    }
  }

  async function remove() {
    if (!action || phrase !== actions[action][1]) return;
    if (action === 'device') {
      await clearDevice();
      window.location.reload();
      return;
    }
    if (action === 'close') {
      const result = await request(uid, 'close_own_account_v1', { action: 'close', confirm: phrase });
      if (result?.closed !== true) throw Error('close');
      accountDataRemoved(uid, true);
      return;
    }
    if (action === 'single' && !selected) return;
    const target = selected ? { kind: selected.kind, id: selected.id, version: selected.version } : 'all';
    const result = await request(uid, 'erase_account_records_v1', { action: 'erase', confirm: phrase, target });
    if (!Number.isInteger(result?.deleted)) throw Error('erase');
    accountDataRemoved(uid, false);
    reset();
    notify('계정 기록 ' + result.deleted + '건을 삭제했어요.');
  }

  function exportsFor(owner: string) {
    return <div className="grid grid-cols-2 gap-2">
      {(['json', 'csv'] as const).map(format =>
        <Button key={format} variant="outline" disabled={busy} onClick={() => run(async () => {
          await download(owner, format);
          notify('다운로드를 요청했어요. 파일을 안전하게 보관하세요.');
        })}>{owner ? '계정 ' : '브라우저 '}{format.toUpperCase()}</Button>)}
    </div>;
  }

  function option(key: Action) {
    return <Button variant="ghost" className="text-red-800 px-2" disabled={busy}
      onClick={() => run(async () => {
        if (key !== 'single') return reset(key);
        const archive = await snapshot(uid);
        const matches = [...(archive.records as Transfer[]).filter(row => validRecord(row, row.date)),
          ...healthRows(archive.health)].sort((a,b) => a.date.localeCompare(b.date));
        if (!matches.length) return notify('개별 삭제할 기록이 없어요.');
        reset(key);
        list(matches.reverse());
      })}>{actions[key][0]}</Button>;
  }

  return <>
    <section className="panel grid gap-3 min-w-0">
      <h2><Database size={21} />내 데이터</h2>
      <p className="hint">{previewMode || apiOrigin ? '이 브라우저의 기록을 내보내거나 삭제하세요.' : '브라우저와 계정의 기록을 내보내거나 삭제하고 회원 탈퇴를 진행할 수 있어요.'}</p>
      <Button className="w-full" variant="outline" onClick={() => show(true)}>내 데이터 관리</Button>
    </section>
    {open && <Sheet title={action ? actions[action][0] : '내 데이터'} close={() => {
      if (!busy) { reset(); show(false); }
    }}>
      <div className="diary-form">
        {action ? <>
          <p>{actions[action][2]} 삭제 후에는 되돌릴 수 없어요.</p>
          {action !== 'device' && <p className="hint">로그인 후 15분 이내에만 가능합니다. 브라우저와 앱에 있는 사본은 별도로 지워 주세요.</p>}
          {action === 'single' && <label className="diary-field">삭제할 기록
            <select className="w-full" disabled={busy} value={index} onChange={e => { choose(e.target.value); type(''); }}>
              <option value="">기록을 선택하세요</option>
              {rows.map((row, i) => <option value={i} key={i}>{row.kind === 'goal' ? '' : row.date + ' · '}{description(row)}</option>)}
            </select>
          </label>}
          <label className="diary-field">확인 문구
            <span><input autoComplete="off" disabled={busy} placeholder={'‘' + actions[action][1] + '’ 입력'}
              value={phrase} onChange={e => type(e.target.value)} /></span>
          </label>
          <div className="grid grid-cols-2 gap-2">
            <Button variant="outline" disabled={busy} onClick={() => reset()}>취소</Button>
            <Button className="bg-red-800 hover:bg-red-900" disabled={busy || phrase !== actions[action][1] || (action === 'single' && !selected)}
              onClick={() => run(remove)}>{action === 'close' ? '탈퇴 확정' : '삭제 확정'}</Button>
          </div>
        </> : <>
          <div><h3 className="font-bold">이 브라우저</h3>
            <p className="hint">내보내기에는 이 브라우저의 기록과 현재 사용자의 운동 초안만 포함됩니다. 브라우저 기록 삭제는 모든 사용자의 초안도 지웁니다.</p></div>
          {exportsFor('')}
          {option('device')}
          {!previewMode && !apiOrigin && <>
            <div className="border-t border-line pt-4"><h3 className="font-bold">내 계정</h3>
              <p className="hint">{uid ? '웹과 앱에서 이 계정으로 보낸 모든 날짜의 기록입니다.' : '로그인하면 서버에 저장된 기록도 관리할 수 있어요.'}</p></div>
            {uid && <>
              {exportsFor(uid)}
              <div className="flex flex-wrap justify-center">{option('single')}{option('all')}{option('close')}</div>
            </>}
          </>}
        </>}
        <p role="status" className="hint">{busy ? '처리 중…' : message}</p>
      </div>
    </Sheet>}
  </>;
}

export function DataControls() {
  const uid = useFeed(state => state.uid) ?? '';
  return <Controls key={uid} uid={uid} />;
}
