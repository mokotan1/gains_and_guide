import { useEffect, useRef, useState } from 'react';
import { emailAuthError } from '@/lib/records-auth';
import { acceptReset, changePassword, requestReset } from '@/lib/records-recovery';
import { Button } from './ui/button';

export function emailScreen() {
  const query = new URLSearchParams(window.location.search);
  return ['records_reset', 'records_recovery', 'records_confirm'].some(k => query.get(k) === '1') ||
    new URLSearchParams(window.location.hash.slice(1)).get('type') === 'invite';
}

export function EmailAccess() {
  const started = useRef(false);
  const [phase, setPhase] = useState<'loading'|'request'|'change'|'done'>('loading');
  const [message, report] = useState('');
  const [busy, block] = useState(false);
  useEffect(() => {
    async function start() {
      const q = new URLSearchParams(window.location.search);
      const fragment = new URLSearchParams(window.location.hash.slice(1));
      const failed = [q,fragment].some(params => params.has('error') || params.has('error_code'));
      const invite = fragment.get('type') === 'invite';
      const confirm = !invite && q.get('records_confirm') === '1';
      window.history.replaceState(null, '', confirm ? '/?records_confirm=1' : '/?records_reset=1');
      if (invite) {
        // Never sign into records with an invitation fragment. Verify ownership
        // via the same browser-bound password flow used by existing accounts.
        report(failed
          ? '초대 링크가 만료됐거나 올바르지 않아요. 운영자에게 다시 초대를 요청하세요.'
          : '초대받은 이메일을 입력해 비밀번호 설정 메일을 받으세요.');
        setPhase('request');
      } else if (confirm) {
        const values = [...q.getAll('code'), ...fragment.getAll('access_token')];
        if (!failed && !values.length) {
          window.location.replace('/#profile');
          return;
        }
        report(!failed && values.length === 1 && values[0].trim()
          ? '인증 링크를 열었어요. 앱이나 웹에서 로그인해 인증 결과를 확인하세요.'
          : '인증 링크가 만료됐거나 올바르지 않아요. 로그인 화면에서 인증 메일을 다시 받으세요.');
        setPhase('done');
      } else if (q.get('records_recovery') === '1') {
        try {
          if (failed || q.getAll('code').length !== 1) throw Error();
          const email = await acceptReset(q.get('code')!);
          report(email ?? '');
          setPhase('change');
        } catch {
          report('링크가 만료됐거나 요청한 브라우저와 달라요. 이 브라우저에서 다시 요청하세요.');
          setPhase('request');
        }
      } else setPhase('request');
    }
    if (!started.current) {
      started.current = true;
      void start();
    }
    // A later email link may only change the fragment of the current document.
    function handleConfirmation() {
      if (new URLSearchParams(window.location.search).get('records_confirm') === '1' ||
          new URLSearchParams(window.location.hash.slice(1)).get('type') === 'invite') void start();
    }
    window.addEventListener('hashchange', handleConfirmation);
    return () => window.removeEventListener('hashchange', handleConfirmation);
  }, []);
  async function submit(form: HTMLFormElement) {
    if (busy) return;
    block(true);
    const data = new FormData(form);
    try {
      if (phase === 'change') {
        const password = String(data.get('password'));
        if (password !== data.get('repeat')) return report('비밀번호가 서로 달라요.');
        await changePassword(password);
        report('비밀번호를 변경했어요. 앱이나 웹에서 새 비밀번호로 로그인하세요.');
      } else {
        await requestReset(String(data.get('email')).trim());
        report('등록된 이메일이라면 비밀번호 설정 메일이 도착해요. 같은 브라우저에서 최신 링크를 여세요.');
      }
      form.reset();
      setPhase('done');
    } catch (error) {
      const detail = error instanceof Error ? emailAuthError(error) : undefined;
      report(detail ?? (phase === 'change' ? '비밀번호를 바꾸지 못했어요. 이전과 다른 비밀번호를 사용하거나 링크를 다시 받으세요.'
        : '메일을 요청하지 못했어요. 연결과 이메일 주소를 확인하세요.'));
    } finally { block(false); }
  }
  return <main className="mx-auto max-w-md px-4 py-12">
    <section className="panel account">
      <h2>Gains &amp; Guide</h2>
      {phase !== 'done' && <p>{phase === 'loading' ? '인증 확인 중…' : '비밀번호 설정·재설정'}</p>}
      {message && <p role="status" className="auth-note break-words">{message}</p>}
      {(phase === 'request' || phase === 'change') &&
        <form className="diary-form" onSubmit={e => {e.preventDefault(); void submit(e.currentTarget);}}>
          {phase === 'request' ? <label className="diary-field">이메일
            <span><input required name="email" type="email" autoComplete="email" placeholder="name@example.com" /></span>
          </label> : <>
            <label className="diary-field">새 비밀번호<span><input required name="password" type="password" autoComplete="new-password" minLength={8} placeholder="8자 이상"/></span></label>
            <label className="diary-field">새 비밀번호 확인<span><input required name="repeat" type="password" autoComplete="new-password" minLength={8}/></span></label>
          </>}
          <Button type="submit" disabled={busy}>{phase === 'request' ? '비밀번호 설정 메일 받기' : '비밀번호 변경'}</Button>
        </form>}
      <Button className="mt-5 w-full" variant="ghost" onClick={() => window.location.replace('/#profile')}>로그인으로 돌아가기</Button>
    </section>
  </main>;
}
