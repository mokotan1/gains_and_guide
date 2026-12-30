import { useEffect, useState, type ReactNode } from 'react';
import {
  Eye, EyeOff,
  Calculator,
  ChevronRight,
  Cloud,
  UserRound,
} from 'lucide-react';
import { type User } from '@supabase/supabase-js';
import { useFeed, withAccountDiary, withAccountWorkouts } from '@/lib/records-sync';
import { apiOrigin, localRecordsMode, previewMode } from '@/lib/records-target';
import { type DiaryData } from '@/lib/diary';
import { dayKey, energy, fmt } from '@/lib/nutrition';
import { useLog } from '@/lib/store';
import {
  account,
  beginSocial,
  emailAuthError,
  finishSocial,
  hasSocialCallback,
  providers,
  availableLogins, type SocialProvider,
} from '@/lib/records-auth';
import { AccountSync } from './account-sync';
import { CalendarImport } from './calendar-import';
import { DataControls } from './data-controls';
import { Button } from './ui/button';
import { bodyLabels, CalculatorSheet, modeLabels } from './nutrition/forms';
import './profile.css';

const fixtureLogin = localRecordsMode && apiOrigin === 'http://127.0.0.1:55331';

function AccountPanel({ data }: { data: DiaryData }) {
  const [user, setUser] = useState<User | null>(null);
  const [social, setSocial] = useState<SocialProvider[]>([]);
  const [visible, setVisible] = useState(false);
  const [register, toggle] = useState(false);
  const [message, report] = useState('');
  const [busy, block] = useState(false);
  const [initializing, setInitializing] = useState(true);
  const [returning, setReturning] = useState(hasSocialCallback);
  useEffect(() => {
    void availableLogins().then(setSocial);
    const {
      data: { subscription },
    } = account().auth.onAuthStateChange((_, session) => {
      setUser(session?.user ?? null);
      setInitializing(false);
      if (session) report('');
    });
    if (hasSocialCallback()) {
      void finishSocial()
        .then(report)
        .finally(() => setReturning(false));
    }
    return () => subscription.unsubscribe();
  }, []);
  async function run(action: () => Promise<void>) {
    if (busy) return;
    report('');
    block(true);
    try {
      await action();
    } catch {
      report('요청을 완료하지 못했어요. 연결 상태를 확인하고 다시 시도하세요.');
    } finally {
      block(false);
    }
  }
  const emailOptions = () => ({emailRedirectTo: window.location.origin + '/?records_confirm=1'});
  async function resend(form: HTMLFormElement) {
    const field = form.querySelector<HTMLInputElement>('[name=email]')!;
    if (!field.reportValidity()) return;
    const { error } = await account().auth.resend({type: 'signup', email: field.value.trim(), options: emailOptions()});
    report(error ? (emailAuthError(error) ?? '인증 메일을 요청하지 못했어요. 이메일과 연결을 확인하세요.')
      : '인증이 필요한 계정이면 메일이 발송됩니다. 스팸함도 확인하세요.');
  }
  async function login(form: HTMLFormElement) {
    const details = new FormData(form);
    const email = String(details.get('email')).trim(),
      password = String(details.get('password'));
    form.querySelector<HTMLInputElement>('[name=password]')!.value = '';
    setVisible(false);
    if (fixtureLogin && !email.endsWith('@example.com')) {
      report('테스트용 주소만 사용할 수 있어요. 실제 계정으로 가입하려면 공개 웹을 이용하세요.');
      return;
    }
    const { data, error } = register
      ? await account().auth.signUp({ email, password, options: emailOptions() })
      : await account().auth.signInWithPassword({ email, password });
    if (error)
      return report(
        emailAuthError(error) ?? (register
          ? '가입을 완료하지 못했어요. 이메일 주소와 비밀번호를 확인하세요.'
          : '이메일과 비밀번호, 이메일 인증 여부를 확인하세요.'),
      );
    toggle(false);
    if (!data.session) {
      report('받은 메일에서 인증한 후 같은 계정으로 로그인하세요.');
    }
  }
  if (user && !returning) return <AccountSync key={user.id} data={data} user={user} />;
  return (
    <section className="panel account">
      <h2>
        <Cloud />
        계정 로그인
      </h2>
      <p className="hint">
        {fixtureLogin ? '로컬 테스트용 · @example.com 주소만 사용하세요. 실제 메일은 발송되지 않아요.' : localRecordsMode
          ? '로컬 테스트용 · 가상 계정만 사용하세요.'
          : '앱에서 웹 자동 동기화를 켜고 같은 계정으로 로그인하세요. 계정 기록은 로그아웃하면 화면에서 사라집니다.'}
      </p>
      {initializing || returning ? (
        <p role="status">로그인을 확인하고 있어요…</p>
      ) : (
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
            {register && <p className="text-sm text-muted">가입 시 이메일과 계정 정보가 인증 서비스에 저장됩니다. <a className="underline" href="/privacy.html" target="_blank" rel="noopener noreferrer">개인정보 처리방침</a></p>}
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
            {!register && !fixtureLogin && <div className="flex flex-wrap justify-center gap-x-5 text-sm font-medium text-primary">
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
      )}
      {busy && <p role="status">처리 중…</p>}
    </section>
  );
}

export function Profile({ data, now, picker }: { data: DiaryData; now: Date; picker: ReactNode }) {
  const [open, edit] = useState(false);
  const rows = useFeed(s => s.rows);
  const history = withAccountWorkouts(useLog((s) => s.history), rows, useFeed(s => s.legacy));
  const sets = history
    .filter((s) => (s.localDate ?? dayKey(new Date(s.date))) === data.date)
    .reduce((sum, s) => sum + s.movements.reduce((c, m) => c + m.sets.length, 0), 0);
  const view = withAccountDiary(data, rows);
  const { bodies, day, prefs, date } = view;
  const uid = useFeed(s => s.uid);
  const fromAccount = useFeed(s => s.health.some(r => r.kind === 'body' && r.date === bodies[0]?.date));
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
                ? body.date + ' 측정 · ' + bodyLabels[body.kind] + (fromAccount ? ' · 계정 기록' : ' · 이 브라우저')
                : uid ? '앱의 웹과 앱 연결에서 신체 기록을 보내거나 여기서 입력하세요.'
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
        <div className="profile-main">
        {previewMode ? (
          <section className="panel account">
            <h2>웹과 앱 연결</h2>
            <p className="hint">미리보기에서는 로그인과 기록 전송을 사용할 수 없습니다.</p>
          </section>
        ) : <AccountPanel data={data} />}
        <CalendarImport />
        <DataControls />
        </div>
      </div>
      {open && <CalculatorSheet key={uid ?? 'local'} data={view} sets={sets} close={() => edit(false)} />}
    </>
  );
}
