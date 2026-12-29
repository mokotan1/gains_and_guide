import { useEffect, useState, type ReactNode } from 'react';
import {
  Eye, EyeOff,
  Calculator,
  ChevronRight,
  Cloud,
  CloudDownload,
  CloudUpload,
  LogOut,
  ShieldCheck,
  UserRound,
} from 'lucide-react';
import { type User } from '@supabase/supabase-js';
import { useFeed, withAccountDiary, withAccountWorkouts } from '@/lib/records-sync';
import { localRecordsMode, previewMode } from '@/lib/records-target';
import { type DiaryData } from '@/lib/diary';
import { dayKey, energy, fmt } from '@/lib/nutrition';
import { useLog } from '@/lib/store';
import {
  account,
  accountLabel,
  beginSocial,
  finishSocial,
  hasSocialCallback,
  providers,
  availableLogins, type SocialProvider,
} from '@/lib/records-auth';
import {
  describeRecord,
  localRecords,
  readAccount,
  receiveRecord,
  recordKey,
  sameContent,
  sendRecord,
  type Transfer,
} from '@/lib/records';
import { Button } from './ui/button';
import { bodyLabels, CalculatorSheet, modeLabels } from './nutrition/forms';
import './profile.css';

function AccountPanel({ data }: { data: DiaryData }) {
  const [user, setUser] = useState<User | null>(null);
  const [social, setSocial] = useState<SocialProvider[]>([]);
  const [visible, setVisible] = useState(false);
  const [register, toggle] = useState(false);
  const [message, report] = useState('');
  const [busy, block] = useState(false);
  const [remote, show] = useState<Transfer[]>();
  const history = useLog((s) => s.history);
  const [initializing, setInitializing] = useState(true);
  const [returning, setReturning] = useState(hasSocialCallback);
  useEffect(() => {
    void availableLogins().then(setSocial);
    const {
      data: { subscription },
    } = account().auth.onAuthStateChange((event, session) => {
      setUser(session?.user ?? null);
      setInitializing(false);
      if (event === 'SIGNED_OUT' || event === 'SIGNED_IN') show(undefined);
    });
    if (hasSocialCallback()) {
      void finishSocial()
        .then(report)
        .finally(() => setReturning(false));
    }
    return () => subscription.unsubscribe();
  }, []);
  const local = new Map(localRecords(data, history).map((r) => [recordKey(r), r]));
  const cloud = new Map(remote?.map((r) => [recordKey(r), r]));
  const keys = [...new Set([...local.keys(), ...cloud.keys()])];
  async function run(action: () => Promise<void>) {
    if (busy) return;
    report('');
    block(true);
    try {
      await action();
    } catch (error) {
      show(undefined);
      report(
        error instanceof Error && error.message === 'conflict'
          ? '계정의 기록이 바뀌었어요. 다시 비교하세요.'
          : '요청을 완료하지 못했어요. 인터넷 연결과 로그인 상태를 확인하고 기록을 다시 비교하세요.',
      );
    } finally {
      block(false);
    }
  }
  const emailOptions = () => ({emailRedirectTo: window.location.origin + '/?records_confirm=1'});
  async function resend(form: HTMLFormElement) {
    const field = form.querySelector<HTMLInputElement>('[name=email]')!;
    if (!field.reportValidity()) return;
    const { error } = await account().auth.resend({type: 'signup', email: field.value.trim(), options: emailOptions()});
    report(error ? (error.status === 429 ? '요청이 많아요. 잠시 후 다시 시도하세요.' : '인증 메일을 요청하지 못했어요. 이메일과 연결을 확인하세요.')
      : '인증이 필요한 계정이면 메일이 발송됩니다. 스팸함도 확인하세요.');
  }
  async function login(form: HTMLFormElement) {
    const details = new FormData(form);
    const email = String(details.get('email')).trim(),
      password = String(details.get('password'));
    form.querySelector<HTMLInputElement>('[name=password]')!.value = '';
    setVisible(false);
    const { data, error } = register
      ? await account().auth.signUp({ email, password, options: emailOptions() })
      : await account().auth.signInWithPassword({ email, password });
    if (error?.status === 429) return report('요청이 많아요. 잠시 후 다시 시도하세요.');
    if (error?.code === 'email_not_confirmed') return report('먼저 이메일을 인증해 주세요. 인증 메일을 다시 받을 수 있어요.');
    if (error)
      return report(
        register
          ? '가입을 완료하지 못했어요. 이메일, 비밀번호와 인증 메일 발송 제한을 확인하세요.'
          : '이메일과 비밀번호, 이메일 인증 여부를 확인하세요.',
      );
    toggle(false);
    if (!data.session) {
      report('받은 메일에서 인증한 후 같은 계정으로 로그인하세요.');
    }
  }
  async function compare() {
    const result = await readAccount(data.date);
    if ((await account().auth.getSession()).data.session?.user.id === user?.id && user) show(result);
  }
  async function move(key: string, upload: boolean) {
    const from = (upload ? local : cloud).get(key)!;
    const to = (upload ? cloud : local).get(key);
    const label = upload ? '계정에 보내기' : '이 브라우저로 가져오기';
    if (
      !user ||
      !confirm(
        [
          label,
          accountLabel(user),
          from.kind === 'goal' ? '모든 날짜' : data.date,
          describeRecord(from),
          to ? '대상의 기존 기록을 선택한 값으로 바꿉니다.' : '',
          upload ? '' : '가져온 기록은 로그아웃 후에도 이 기기에 남습니다.',
        ]
          .filter(Boolean)
          .join('\n'),
      )
    )
      return;
    if ((await account().auth.getSession()).data.session?.user.id !== user.id) throw Error('login');
    if (upload) await sendRecord(from, to?.version ?? 0);
    else await receiveRecord(from, to?.version ?? 0);
    await compare();
    report(upload ? '계정에 저장했어요. 앱에서 같은 날짜를 비교하세요.' : '이 브라우저에 저장했어요.');
  }
  return (
    <section className="panel account">
      <h2>
        <Cloud />
        웹과 앱 연결
      </h2>
      <p className="hint">
        {localRecordsMode
          ? '로컬 테스트용입니다. 가상 계정과 예시 기록만 사용하세요. 개인 기록은 여기에서 보이지 않아요.'
          : '앱에서 웹 자동 동기화를 켜고 같은 계정으로 로그인하세요. 계정 기록은 로그아웃하면 화면에서 사라집니다.'}
      </p>
      {initializing || returning ? (
        <p role="status">로그인을 확인하고 있어요…</p>
      ) : !user ? (
        <>
          <form
            className="diary-form"
            onSubmit={(e) => {
              e.preventDefault();
              const form = e.currentTarget;
              void run(() => login(form));
            }}
          >
            <label className="diary-field">
              이메일
              <span>
                <input
                  name="email"
                  type="email"
                  required
                  autoComplete={localRecordsMode ? 'off' : 'email'}
                  placeholder="name@example.com"
                />
              </span>
            </label>
            <label className="diary-field">
              비밀번호
              <span>
                <input
                  name="password"
                  type={visible ? 'text' : 'password'}
                  required
                  minLength={register ? 8 : 1}
                  autoComplete={register || localRecordsMode ? 'new-password' : 'current-password'}
                  placeholder={register ? '8자 이상' : '비밀번호 입력'}
                />
                <button type="button" aria-label={visible ? '비밀번호 숨기기' : '비밀번호 보기'}
                  className="p-2 text-muted" onClick={() => setVisible(!visible)}>
                  {visible ? <EyeOff size={19}/> : <Eye size={19}/>}
                </button>
              </span>
            </label>
            <Button disabled={busy} type="submit">
              {register ? (localRecordsMode ? '테스트 계정 만들기' : '인증 메일 받기') : '로그인'}
            </Button>
            <Button
              variant="ghost"
              disabled={busy}
              onClick={(e) => {
                const password = e.currentTarget.form?.querySelector<HTMLInputElement>('[name=password]');
                if (password) password.value = '';
                setVisible(false);
                toggle(!register);
                report('');
              }}
            >
              {register ? '로그인으로 돌아가기' : '이메일로 가입하기'}
            </Button>
            {!register && <div className="flex flex-wrap justify-center gap-x-5 text-sm font-medium text-primary">
              <button type="button" className="min-h-10" disabled={busy} onClick={e => {
                const form = e.currentTarget.form!;
                void run(() => resend(form));
              }}>인증 메일 재발송</button>
              <button type="button" className="min-h-10" disabled={busy} onClick={() => window.location.replace('/?records_reset=1')}>비밀번호 재설정</button>
            </div>}
          </form>
          {message && (
            <p className="auth-note" role="status">
              {message}
            </p>
          )}
          {!register && social.length > 0 && (
            <>
              <div className="account-divider">또는 간편 로그인</div>
              <div className="social-logins">
                {social.map((provider) => (
                  <button
                    type="button"
                    key={provider}
                    data-service={provider}
                    disabled={busy}
                    onClick={() => run(async () => report(await beginSocial(provider)))}
                  >
                    <svg viewBox="0 0 24 24" aria-hidden="true" width="20" height="20">
                      {provider === 'google' ? (
                        <>
                          <path
                            fill="#4285F4"
                            d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.76h3.57c2.08-1.92 3.28-4.74 3.28-8.08z"
                          />
                          <path
                            fill="#34A853"
                            d="M12 23c2.97 0 5.46-.98 7.28-2.67l-3.57-2.76c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84A11 11 0 0012 23z"
                          />
                          <path
                            fill="#FBBC05"
                            d="M5.84 14.09a6.6 6.6 0 010-4.18V7.07H2.18a11 11 0 000 9.86z"
                          />
                          <path
                            fill="#EA4335"
                            d="M12 5.38c1.62 0 3.06.56 4.2 1.64l3.15-3.15A10.55 10.55 0 0012 1 11 11 0 002.18 7.07l3.66 2.84C6.71 7.31 9.14 5.38 12 5.38z"
                          />
                        </>
                      ) : provider === 'kakao' ? (
                        <path d="M12 2C5.92 2 1 5.85 1 10.6c0 3.04 2.02 5.7 5.06 7.24l-1.08 3.97c-.11.4.23.56.5.38l4.73-3.1c.58.08 1.18.12 1.79.12 6.08 0 11-3.85 11-8.61S18.08 2 12 2Z" />
                      ) : (
                        <path fill="#fff" d="M2 2h6.5l7 10V2H22v20h-6.5l-7-10v10H2Z" />
                      )}
                    </svg>
                    {provider === 'google'
                      ? 'Google 계정으로 로그인'
                      : providers[provider].label + ' 로그인'}
                  </button>
                ))}
              </div>
            </>
          )}
        </>
      ) : (
        <>
          <div className="account-user">
            <b>{accountLabel(user)}</b>
            <Button
              variant="ghost"
              disabled={busy}
              onClick={() =>
                run(async () => {
                  await account().auth.signOut({ scope: 'local' });
                  show(undefined);
                })
              }
            >
              <LogOut />
              로그아웃
            </Button>
          </div>
          <p className="hint">앱에서 보낸 기록은 자동으로 표시됩니다. 같은 항목이 다르면 브라우저에 저장한 값을 우선합니다. 아래에서 비교하고 직접 변경할 수 있어요.</p>
          <Button className="w-full" disabled={busy} onClick={() => run(compare)}>
            {data.date} 기록 비교
          </Button>
        </>
      )}
      {busy && <p role="status">처리 중…</p>}
      {user && message && <p role="status">{message}</p>}
      {user &&
        remote &&
        (!keys.length ? (
          <p className="hint">이 날짜에는 옮길 기록이 없어요.</p>
        ) : (
          keys.map((k) => {
            const here = local.get(k),
              there = cloud.get(k),
              identical = here && there && sameContent(here, there),
              locked = here && there && here.kind === 'workout';
            return (
              <div key={k} className="exchange-item">
                {here && <p>기기 · {describeRecord(here)}</p>}
                {there && <p>계정 · {describeRecord(there)}</p>}
                {identical && !locked ? (
                  <small>양쪽 기록이 일치해요.</small>
                ) : locked ? (
                  <small>양쪽에 저장된 운동입니다.</small>
                ) : (
                  <div>
                    {here && (
                      <Button variant="outline" disabled={busy} onClick={() => run(() => move(k, true))}>
                        <CloudUpload />
                        계정에 보내기
                      </Button>
                    )}
                    {there && (
                      <Button
                        variant="outline"
                        disabled={busy}
                        onClick={() => run(() => move(k, false))}
                      >
                        <CloudDownload />
                        가져오기
                      </Button>
                    )}
                  </div>
                )}
              </div>
            );
          })
        ))}
      <p className="account-privacy">
        <ShieldCheck size={19} />
        체성분과 건강 데이터는 이 기기에만 남아요. 가져온 기록은 로그아웃 후에도 남으니 개인 기기에서만
        사용하세요.
      </p>
    </section>
  );
}

export function Profile({ data, now, picker }: { data: DiaryData; now: Date; picker: ReactNode }) {
  const [open, edit] = useState(false);
  const rows = useFeed(s => s.rows);
  const history = withAccountWorkouts(useLog((s) => s.history), rows);
  const sets = history
    .filter((s) => (s.localDate ?? dayKey(new Date(s.date))) === data.date)
    .reduce((sum, s) => sum + s.movements.reduce((c, m) => c + m.sets.length, 0), 0);
  const { bodies, day, prefs, date } = withAccountDiary(data, rows);
  const body = bodies[0];
  const weight = day.activity.fastingWeight ?? bodies.find((b) => b.weight)?.weight;
  const { resting, target, protein } = energy(
    body,
    prefs.settings,
    day.activity,
    sets,
    0,
    date,
    now,
    weight,
  );
  const unit = (x: number | undefined, s: string) => (x === undefined ? '—' : fmt(x) + s);
  return (
    <>
      <div className="diary-title">
        <h1>프로필</h1>
        {picker}
      </div>
      <div className="profile-grid">
        <div className="profile-main">
          <section className="body-card">
            <h2>
              <UserRound />내 신체 정보
            </h2>
            <p>
              {body
                ? body.date + ' 측정 · ' + bodyLabels[body.kind]
                : '신체 정보를 입력해 하루 섭취 목표를 계산해 보세요.'}
            </p>
            <div className="body-values">
              <div>
                체중<strong>{unit(body?.weight, ' kg')}</strong>
              </div>
              <div>
                골격근량<strong>{unit(body?.muscle, ' kg')}</strong>
              </div>
              <div>
                키<strong>{unit(body?.height, ' cm')}</strong>
              </div>
            </div>
            <Button variant="accent" onClick={() => edit(true)}>
              <Calculator />
              기초대사량 계산기
            </Button>
          </section>
          <section className="panel">
            <h2>
              <Calculator />
              에너지와 섭취 목표
            </h2>
            <div className="profile-targets">
              <div>
                기초대사량<strong>{resting === undefined ? '—' : fmt(resting, 0) + ' kcal'}</strong>
              </div>
              <div>
                하루 섭취 목표<strong>{unit(target, ' kcal')}</strong>
              </div>
            </div>
            <div className="nutrient-row">
              <span>목표 방식</span>
              <b>{modeLabels[prefs.settings.mode]}</b>
            </div>
            <div className="nutrient-row">
              <span>생활 활동 계수</span>
              <b>{prefs.settings.factor}</b>
            </div>
            <div className="nutrient-row">
              <span>단백질 목표</span>
              <b>{unit(protein, ' g')}</b>
            </div>
            <div className="form-actions mt-5">
              <Button variant="outline" onClick={() => edit(true)}>
                체성분·목표 수정
              </Button>
              <Button
                variant="ghost"
                onClick={() => {
                  window.location.hash = 'nutrition';
                }}
              >
                식단 보기
                <ChevronRight />
              </Button>
            </div>
          </section>
        </div>
        {previewMode ? (
          <section className="panel account">
            <h2>웹과 앱 연결</h2>
            <p className="hint">미리보기에서는 로그인과 기록 전송을 사용할 수 없습니다.</p>
          </section>
        ) : <AccountPanel data={data} />}
      </div>
      {open && <CalculatorSheet data={data} sets={sets} close={() => edit(false)} />}
    </>
  );
}
