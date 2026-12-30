import { createClient, type SupabaseClient, type User } from '@supabase/supabase-js';

import { apiOrigin, project, publishableKey, localRecordsMode, previewMode } from './records-target';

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
    paths: ['/oauth2/authorize'],
  },
} as const;
export type SocialProvider = keyof typeof providers;
export const socialProviders = Object.keys(providers) as SocialProvider[];

const inviteRequired = '새 계정은 초대로만 만들 수 있어요. 기존 계정으로 로그인하거나 운영자에게 초대를 요청하세요.';

export function emailAuthError(error: { code?: string; status?: number; message?: string }) {
  if (error.code === 'signup_disabled' || /signups? (?:are )?(?:disabled|not allowed)/i.test(error.message ?? ''))
    return inviteRequired;
  if (error.code === 'email_address_not_authorized' || /email address not authorized/i.test(error.message ?? ''))
    return '현재 발송 설정으로는 이 주소에 메일을 보낼 수 없어요. 운영자에게 문의하세요.';
  if (error.code === 'over_email_send_rate_limit' || error.status === 429)
    return '요청 한도를 초과했어요. 잠시 후 다시 시도하세요.';
  if (error.code === 'email_address_invalid') return '이메일 주소를 확인해 주세요.';
  if (error.code === 'weak_password') return '더 강한 비밀번호로 다시 시도하세요.';
  if (error.code === 'email_not_confirmed') return '먼저 이메일을 인증해 주세요. 인증 메일을 다시 받을 수 있어요.';
  if (error.status && error.status >= 500) return '인증 서버에 문제가 있어요. 잠시 후 다시 시도하세요.';
}

// The public settings endpoint lists built-in providers. The records project
// also has a manually enabled custom OIDC provider, absent on some Auth versions.
export function configuredProviders(external: unknown): SocialProvider[] {
  if (!external || typeof external !== 'object' || Array.isArray(external)) return [];
  const flags = external as Record<string, unknown>;
  return socialProviders.filter(p => flags[p] === true ||
    (p === 'custom:naver' && !(p in flags) && typeof flags.email === 'boolean'));
}

// GoTrue appends "scopes" to Kakao defaults including account_email.
// Keep singular scope explicitly empty. Omitting it restores email, image
// and nickname defaults, none of which this app requests (Kakao KOE205).
const kakaoScope = '';
const naverScope = 'openid profile';

export async function availableLogins(): Promise<SocialProvider[]> {
  if (localRecordsMode) return [];
  try {
    const response = await fetch(project + '/auth/v1/settings', {
      credentials: 'omit', redirect: 'error', cache: 'no-store', headers: { apikey: publishableKey },
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) return [];
    const { external } = await response.json();
    return configuredProviders(external);
  } catch {
    return [];
  }
}

const pendingKey = apiOrigin
  ? 'gg-records-login-v1:' + apiOrigin
  : localRecordsMode ? 'gg-records-login-test-v1' : 'gg-records-login-v1';
const lifetime = 10 * 60_000;
type Attempt = { provider: SocialProvider; created: number; verifier: string };

function isNaver(provider: unknown) {
  return provider === 'custom:naver' || provider === 'naver';
}

function naverNickname(user: User) {
  const fetched = activeLogin?.naver;
  if (fetched && fetched.uid === user.id) return fetched.nickname;
  const identities = (Array.isArray(user.identities) ? user.identities : []).filter(
    identity => isNaver(identity?.provider),
  );
  const profiles = [...identities.map(identity => identity.identity_data), user.user_metadata];
  const normalize = (value: unknown) => typeof value === 'string'
    ? value.replace(/\s/gu, ' ').replace(/[\p{Cc}\p{Cf}]/gu, '').replace(/ +/g, ' ').trim().normalize('NFC')
    : '';
  // Some OIDC providers mirror the subject in preferred_username.
  const identifiers = new Set([
    user.id, ...identities.flatMap(identity => [identity.id, identity.identity_id, identity.user_id]),
    ...profiles.flatMap(profile => [
      profile?.id, profile?.sub, profile?.provider_id,
      profile?.response?.id, profile?.response?.sub, profile?.response?.provider_id,
    ]),
  ].map(normalize));
  const candidates = [
    ...profiles.flatMap(profile => [profile?.nickname, profile?.response?.nickname]),
    ...profiles.map(profile => profile?.preferred_username),
  ];
  for (const candidate of candidates) {
    const nickname = normalize(candidate);
    if (nickname && !nickname.includes('@') && !identifiers.has(nickname))
      return Array.from(nickname).slice(0, 32).join('');
  }
}

export function accountLabel(user: User) {
  const id = user.app_metadata?.provider;
  if (isNaver(id)) return naverNickname(user) ?? '네이버 계정';
  const provider = socialProviders.find((p) => p === id);
  return (
    user.email?.trim() ||
    (provider ? providers[provider].label : '연결된') + ' 계정 · ' + user.id.slice(0, 8)
  );
}

// Live credentials stay in this document. sessionStorage is copied by window.open,
// so it is only a one-use handoff between the outgoing page and its own reload.
const sessionSlot = 'gg-records-session-v1:' + project;
const markerPrefix = 'gg-records-active:' + project + ':';
const memory = new Map<string, string>();
type Login = { group?: string; invalidate: () => void; naver?: {uid: string; nickname: string} };
let activeLogin: Login | undefined;

function isActive(group: string) {
  try {
    return localStorage.getItem(markerPrefix + group) === '1';
  } catch {
    return false;
  }
}

// Only a sanitized Naver nickname may accompany the one-use reload handoff.
// Never persist provider credentials, identities or raw profile metadata.
function sessionForTab(raw: string) {
  const { access_token, refresh_token, expires_at, expires_in, token_type, user } = JSON.parse(raw);
  if (typeof access_token !== 'string' || !access_token ||
      typeof refresh_token !== 'string' || !refresh_token ||
      !Number.isFinite(expires_at) || typeof user?.id !== 'string' || !user.id) {
    throw Error('Invalid records session');
  }
  const naver = isNaver(user.app_metadata?.provider);
  const nickname = naver ? naverNickname(user) : undefined;
  return {
    access_token, refresh_token, expires_at, expires_in, token_type,
    user: {
      id: user.id,
      email: !naver && typeof user.email === 'string' ? user.email : '',
      app_metadata: { provider: user.app_metadata?.provider },
      ...(nickname && { user_metadata: { nickname } }),
    },
  };
}

function recordsStorage(storageKey: string) {
  function forget() {
    const group = activeLogin?.group;
    activeLogin = undefined;
    memory.delete(storageKey);
    try {
      if (group) localStorage.removeItem(markerPrefix + group);
    } catch {
      // Storage can become unavailable during a session.
    }
  }

  function invalidate() {
    // Drop the rejected session before the SDK can try to refresh it. Its
    // local sign-out then notifies subscribers without a second revoke.
    forget();
    void account().auth.signOut({ scope: 'local' });
  }

  function checkLogout() {
    const group = activeLogin?.group;
    if (group && !isActive(group)) invalidate();
  }
  window.addEventListener('storage', event => {
    if (event.key === null || event.key === markerPrefix + activeLogin?.group) checkLogout();
  });
  window.addEventListener('pageshow', checkLogout);
  document.addEventListener('visibilitychange', checkLogout);

  const navigation = (window as Window & { navigation?: { currentEntry?: { key: string } } }).navigation;
  const entryKey = () => navigation?.currentEntry?.key ?? null;

  // Consume before the SDK starts. Reject normal navigations, old persistent
  // sessions and revoked or stale copies, even if the browser missed storage events.
  try {
    const raw = sessionStorage.getItem(sessionSlot);
    sessionStorage.removeItem(sessionSlot);
    const entry = performance.getEntriesByType('navigation')[0] as PerformanceNavigationTiming | undefined;
    if (raw && entry?.type === 'reload') {
      const { group, savedAt, entryKey: previous } = JSON.parse(raw);
      const age = Date.now() - savedAt;
      if (previous === entryKey() && typeof group === 'string' && isActive(group) &&
          Number.isFinite(savedAt) && age >= 0 && age < 60_000) {
        memory.set(storageKey, JSON.stringify(sessionForTab(raw)));
        activeLogin = { group, invalidate };
      }
    }
  } catch {
    // Corrupt or unavailable storage starts signed out.
  }

  // Browser-initiated reloads may skip the Navigation API's navigate event.
  // A cached document retains its own in-memory session and checks it on pageshow.
  window.addEventListener('pagehide', event => {
    if (!event.isTrusted || event.persisted) return;
    const group = activeLogin?.group;
    const raw = memory.get(storageKey);
    if (!raw || !group || !isActive(group)) return;
    try {
      sessionStorage.setItem(sessionSlot, JSON.stringify({
        ...sessionForTab(raw), group, savedAt: Date.now(), entryKey: entryKey(),
      }));
    } catch {
      // A failed handoff requires a fresh login.
    }
  });

  return {
    getItem(key: string) {
      return memory.get(key) ?? null;
    },
    setItem(key: string, value: string) {
      if (key === storageKey) {
        const session = JSON.parse(value);
        delete session.provider_token;
        delete session.provider_refresh_token;
        value = JSON.stringify(session);
      }
      memory.set(key, value);
      if (key !== storageKey || activeLogin) return;
      // Independent logins never share a marker. Refreshes cannot recreate it.
      const login: Login = { invalidate };
      activeLogin = login;
      try {
        const group = crypto.randomUUID();
        localStorage.setItem(markerPrefix + group, '1');
        login.group = group;
      } catch {
        // Memory-only login when browser storage is disabled.
      }
    },
    removeItem(key: string) {
      if (key === storageKey) forget();
      else memory.delete(key);
    },
  };
}
let client: SupabaseClient | undefined;
let verifierKey = '';
export function account() {
  if (previewMode) throw Error('Records unavailable in preview');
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
      storage: recordsStorage(storageKey),
    },
  });
  return client;
}

// Bind each RPC to the login that started it. A late success or rejection
// from a previous login must not update or sign out a new account.
export function guardRecordRequest() {
  const login = activeLogin;
  function check(status?: number) {
    if (!login || activeLogin !== login) throw Error('login');
    if (status === 401 || status === 403 || (login.group && !isActive(login.group))) {
      login.invalidate();
      throw Error('login');
    }
  }
  check();
  return check;
}

export function forgetClosedAccount() {
  activeLogin?.invalidate();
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

function validNaverScope(params: URLSearchParams, key: 'scope' | 'scopes') {
  return params.getAll(key).length === 1 && params.get(key) === naverScope &&
    !params.has(key === 'scope' ? 'scopes' : 'scope') &&
    !params.has('prompt') && !params.has('auth_type');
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
      (provider !== 'custom:naver' || validNaverScope(u.searchParams, 'scope')) &&
      (provider !== 'kakao' || (!u.searchParams.has('scopes') &&
        (!u.searchParams.has('scope') || single('scope') === kakaoScope))) &&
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
        ...(provider === 'kakao' && { queryParams: { scope: kakaoScope } }),
        ...(provider === 'custom:naver' && { scopes: naverScope }),
      },
    });
    if (error || !data.url) throw Error();
    const authUrl = new URL(data.url);
    if (
      authUrl.origin !== project ||
      authUrl.pathname !== '/auth/v1/authorize' ||
      authUrl.searchParams.get('provider') !== provider ||
      authUrl.searchParams.get('redirect_to') !== window.location.origin + '/?records_login=1' ||
      authUrl.searchParams.get('code_challenge_method') !== 's256' ||
      !authUrl.searchParams.get('code_challenge') ||
      (provider === 'custom:naver' && !validNaverScope(authUrl.searchParams, 'scopes')) ||
      (provider === 'kakao' && (authUrl.searchParams.getAll('scope').length !== 1 ||
        authUrl.searchParams.get('scope') !== kakaoScope || authUrl.searchParams.has('scopes')))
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
      const target = new URL(url);
      if (provider === 'kakao') target.searchParams.delete('scope');
      destination = target.href;
    } else {
      if ([400, 404, 422].includes(response.status))
        return label + ' 로그인 설정을 확인할 수 없어요. 잠시 후 다시 시도하거나 이메일로 로그인하세요.';
      throw Error();
    }
    // Only the one-time PKCE verifier survives this tab's navigation.
    sessionStorage.setItem(pendingKey, JSON.stringify({ provider, created: Date.now(), verifier }));
    window.location.assign(destination);
    return '';
  } catch {
    return label + ' 로그인을 시작할 수 없어요. 연결과 브라우저 저장 설정을 확인하세요.';
  } finally {
    memory.delete(verifierKey);
  }
}

export function hasSocialCallback() {
  return new URLSearchParams(window.location.search).get('records_login') === '1';
}

export async function finishSocial(): Promise<string> {
  const query = new URLSearchParams(window.location.search);
  const hash = window.location.hash;
  const fragment = new URLSearchParams(hash.slice(1));
  const code = query.get('code');
  window.history.replaceState(null, '', '/#profile');
  try {
    const raw = sessionStorage.getItem(pendingKey);
    sessionStorage.removeItem(pendingKey);
    const attempt: Attempt | null = raw ? JSON.parse(raw) : null;
    if (!attempt || !validAttempt(attempt, Date.now()))
      return '로그인 요청이 만료됐어요. 이 탭에서 다시 시작하세요.';
    const label = providers[attempt.provider].label;
    const reason = query.get('error') || fragment.get('error');
    const errorCode = query.get('error_code') || fragment.get('error_code') || reason;
    if (errorCode === 'signup_disabled') return inviteRequired;
    if (errorCode === 'bad_oauth_state' || errorCode === 'flow_state_expired')
      return label + ' 인증 요청이 만료됐거나 유효하지 않아요. 이 탭에서 로그인을 다시 시작하세요.';
    if (reason === 'access_denied') return label + ' 로그인이 취소됐어요. 다시 시도할 수 있어요.';
    if (query.has('error') || fragment.has('error') || query.has('error_code') || fragment.has('error_code'))
      return label + ' 인증을 완료하지 못했어요. 계정의 이용 권한과 로그인 설정을 확인하세요.';
    if (
      query.getAll('records_login').length !== 1 ||
      hash ||
      !code?.trim() ||
      code.length > 1024 ||
      query.getAll('code').length !== 1
    )
      return label + ' 인증 링크가 올바르지 않아요. 로그인을 다시 시작하세요.';
    const auth = account().auth;
    memory.set(verifierKey, attempt.verifier);
    const { data, error } = await auth.exchangeCodeForSession(code);
    if (error?.code === 'signup_disabled') return inviteRequired;
    if (error || !data.session) throw Error();
    const login = activeLogin;
    const { user, provider_token, access_token } = data.session;
    if (login && !apiOrigin && !localRecordsMode && attempt.provider === 'custom:naver' &&
        isNaver(user.app_metadata?.provider) && provider_token && !naverNickname(user)) {
      // OIDC sign-in alone may supply just a subject. Resolve the nickname once
      // on the callback, without retaining the provider credential on reload.
      try {
        const response = await fetch(project + '/functions/v1/naver-nickname', {
          method: 'POST', redirect: 'error', credentials: 'omit', cache: 'no-store',
          headers: { 'Content-Type': 'application/json', apikey: publishableKey,
            Authorization: 'Bearer ' + access_token },
          body: JSON.stringify({provider_token}), signal: AbortSignal.timeout(6500),
        });
        if (response.status === 200 && login === activeLogin) {
          const { nickname } = await response.json();
          const name = naverNickname({...user, user_metadata: {...user.user_metadata, nickname}});
          if (name && login === activeLogin) login.naver = {uid: user.id, nickname: name};
        }
      } catch {
        // An optional profile permission must never prevent sign-in.
      }
    }
    return '';
  } catch {
    return '로그인 인증을 완료하지 못했어요. 다시 시도하세요.';
  } finally {
    memory.delete(verifierKey);
  }
}
