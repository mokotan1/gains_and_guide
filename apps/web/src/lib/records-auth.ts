import { createClient, type SupabaseClient, type User } from '@supabase/supabase-js';

import { project, publishableKey, localRecordsMode } from './records-target';

export const providers = {
  google: {
    label: 'Google',
    host: 'accounts.google.com',
    paths: ['/o/oauth2/auth', '/o/oauth2/v2/auth'],
  },
  kakao: { label: '카카오', host: 'kauth.kakao.com', paths: ['/oauth/authorize'] },
  'custom:naver': {
    label: '네이버',
    host: 'nid.naver.com',
    paths: ['/oauth2/authorize', '/oauth2.0/authorize'],
  },
} as const;
export type SocialProvider = keyof typeof providers;
export const socialProviders = Object.keys(providers) as SocialProvider[];
export async function availableLogins(): Promise<SocialProvider[]> {
  if (localRecordsMode) return [];
  try {
    const response = await fetch(project + '/auth/v1/settings', {
      credentials: 'omit', redirect: 'error', headers: { apikey: publishableKey },
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) return [];
    const { external } = await response.json();
    return socialProviders.filter(p => external?.[p] === true);
  } catch {
    return [];
  }
}

const pendingKey = localRecordsMode ? 'gg-records-login-test-v1' : 'gg-records-login-v1';
const lifetime = 10 * 60_000;
type Attempt = { provider: SocialProvider; created: number; verifier: string };

export function accountLabel(user: User) {
  const id = user.app_metadata?.provider;
  const provider = socialProviders.find((p) => p === id || p === 'custom:' + id);
  return (
    user.email?.trim() ||
    (provider ? providers[provider].label : '연결된') + ' 계정 · ' + user.id.slice(0, 8)
  );
}

// Keep the SDK session and provider tokens in this document only. A unique
// storage key also isolates its BroadcastChannel from other accounts in other tabs.
const memory = new Map<string, string>();
let client: SupabaseClient | undefined;
let verifierKey = '';
export function account() {
  if (client) return client;
  const storageKey = 'gg-records-' + crypto.randomUUID();
  verifierKey = storageKey + '-code-verifier';
  client = createClient(project, publishableKey, {
    auth: {
      flowType: 'pkce',
      autoRefreshToken: true,
      detectSessionInUrl: false,
      storageKey,
      persistSession: true,
      storage: {
        getItem: (key) => memory.get(key) ?? null,
        setItem: (key, value) => {
          memory.set(key, value);
        },
        removeItem: (key) => {
          memory.delete(key);
        },
      },
    },
  });
  return client;
}

export function validAttempt(attempt: Attempt | null, now: number) {
  return (
    !!attempt &&
    socialProviders.includes(attempt.provider) &&
    Number.isFinite(attempt.created) &&
    now >= attempt.created &&
    now - attempt.created <= lifetime &&
    typeof attempt.verifier === 'string' &&
    attempt.verifier.length > 0 &&
    attempt.verifier.length <= 512
  );
}

export function allowedDestination(provider: SocialProvider, address: string) {
  try {
    const u = new URL(address);
    const single = (key: string) =>
      u.searchParams.getAll(key).length === 1 ? u.searchParams.get(key) : null;
    return (
      u.origin === 'https://' + providers[provider].host &&
      !u.username &&
      !u.password &&
      !u.hash &&
      providers[provider].paths.some((path) => path === u.pathname) &&
      single('redirect_uri') === project + '/auth/v1/callback' &&
      single('response_type') === 'code' &&
      !!single('client_id') &&
      !!single('state')
    );
  } catch {
    return false;
  }
}

export async function beginSocial(provider: SocialProvider): Promise<string> {
  const label = providers[provider].label;
  try {
    sessionStorage.removeItem(pendingKey);
    const { data, error } = await account().auth.signInWithOAuth({
      provider,
      options: {
        redirectTo: window.location.origin + '/?records_login=1',
        skipBrowserRedirect: true,
      },
    });
    if (error || !data.url) throw Error();
    const authUrl = new URL(data.url);
    if (
      authUrl.origin !== project ||
      authUrl.pathname !== '/auth/v1/authorize' ||
      authUrl.searchParams.get('provider') !== provider ||
      authUrl.searchParams.get('code_challenge_method') !== 's256'
    )
      throw Error();
    const verifier = memory.get(verifierKey);
    if (!verifier) throw Error();

    // Detect a disabled provider without sending the user to a raw API error.
    // Do not follow a cross-origin redirect with our project's apikey.
    const response = await fetch(authUrl, {
      redirect: 'manual',
      credentials: 'omit',
      headers: { apikey: publishableKey },
      referrerPolicy: 'no-referrer',
      signal: AbortSignal.timeout(10000),
    });
    let destination: string;
    if (response.type === 'opaqueredirect') {
      authUrl.searchParams.delete('skip_http_redirect');
      destination = authUrl.href;
    } else if (response.ok) {
      const { url } = await response.json();
      if (!allowedDestination(provider, url)) throw Error();
      destination = url;
    } else {
      if (response.status === 400 || response.status === 422)
        return label + ' 로그인은 아직 설정되지 않았어요. 지금은 이메일로 로그인해 주세요.';
      throw Error();
    }
    // Only the one-time PKCE verifier survives this tab's navigation.
    sessionStorage.setItem(pendingKey, JSON.stringify({ provider, created: Date.now(), verifier }));
    window.location.assign(destination);
    return '';
  } catch {
    return label + ' 로그인을 시작할 수 없어요. 연결과 브라우저 저장 설정을 확인하세요.';
  }
}

export function hasSocialCallback() {
  return new URLSearchParams(window.location.search).get('records_login') === '1';
}

export async function finishSocial(): Promise<string> {
  const query = new URLSearchParams(window.location.search);
  const fragment = new URLSearchParams(window.location.hash.slice(1));
  const code = query.get('code');
  window.history.replaceState(null, '', '/#profile');
  try {
    const raw = sessionStorage.getItem(pendingKey);
    sessionStorage.removeItem(pendingKey);
    const attempt: Attempt | null = raw ? JSON.parse(raw) : null;
    if (!attempt || !validAttempt(attempt, Date.now()))
      return '로그인 요청이 만료됐어요. 이 탭에서 다시 시작하세요.';
    if (
      query.has('error') ||
      fragment.has('error') ||
      !code?.trim() ||
      code.length > 1024 ||
      query.getAll('code').length !== 1
    )
      return '로그인이 취소되었거나 인증을 완료하지 못했어요.';
    const auth = account().auth;
    memory.set(verifierKey, attempt.verifier);
    const { data, error } = await auth.exchangeCodeForSession(code);
    if (error || !data.session) throw Error();
    return '';
  } catch {
    return '로그인 인증을 완료하지 못했어요. 다시 시도하세요.';
  } finally {
    memory.delete(verifierKey);
  }
}
