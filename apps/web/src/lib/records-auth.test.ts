import { afterEach, expect, it, vi } from 'vitest';
import type { User } from '@supabase/supabase-js';
import { accountLabel, allowedDestination, configuredProviders, emailAuthError, finishSocial, validAttempt } from './records-auth';
import { project } from './records-target';

const redirect = project + '/auth/v1/callback';
const params = new URLSearchParams({
  redirect_uri: redirect,
  client_id: 'app',
  response_type: 'code',
  state: 'example',
});

afterEach(() => vi.unstubAllGlobals());

it('기본 공급자만 있는 설정에서는 등록된 네이버를 보완하고 명시적 비활성화는 존중한다', () => {
  expect(configuredProviders({ email: true, google: true, kakao: true })).toEqual(['google', 'kakao', 'custom:naver']);
  expect(configuredProviders({ email: true, kakao: true, 'custom:naver': false })).toEqual(['kakao']);
  expect(configuredProviders({ email: true, 'custom:naver': 'true' })).toEqual([]);
  expect(configuredProviders({ 'custom:naver': true })).toEqual(['custom:naver']);
  for (const invalid of [null, false, {}, [], 'naver']) expect(configuredProviders(invalid)).toEqual([]);
});

it('카카오의 허용된 동의 항목만 사용한다', () => {
  const url = 'https://kauth.kakao.com/oauth/authorize?' + params;
  expect(allowedDestination('kakao', url + '&scope=')).toBe(true);
  expect(allowedDestination('kakao', url + '&scope=&scope=')).toBe(false);
  expect(allowedDestination('kakao', url + '&scope=&scopes=account_email')).toBe(false);
  expect(allowedDestination('kakao', url + '&scope=profile_nickname%2Cprofile_image')).toBe(false);
  expect(allowedDestination('kakao', url + '&scope=account_email')).toBe(false);
  expect(allowedDestination('kakao', url + '&scope=profile_nickname%2Cprofile_image&scope=account_email')).toBe(false);
});

it('허용된 로그인 화면과 프로젝트 콜백만 통과한다', () => {
  const address = 'https://nid.naver.com/oauth2/authorize?scope=openid%20profile&' + params;
  expect(allowedDestination('custom:naver', address)).toBe(true);
  expect(allowedDestination('custom:naver', address.replace('%20profile', ''))).toBe(false);
  expect(allowedDestination('custom:naver', address.replace('scope=openid%20profile&', ''))).toBe(false);
  expect(allowedDestination('custom:naver', address.replace('profile', 'profile%20email'))).toBe(false);
  for (const extra of ['prompt=consent', 'prompt=none', 'auth_type=reprompt', 'scope=openid', 'scopes=openid'])
    expect(allowedDestination('custom:naver', address + '&' + extra)).toBe(false);
  expect(allowedDestination('custom:naver', address.replace('oauth2/', 'oauth2.0/'))).toBe(false);
  expect(allowedDestination('kakao', 'https://kauth.kakao.com/oauth/authorize?' + params)).toBe(true);
  expect(allowedDestination('google', 'https://accounts.google.com/o/oauth2/v2/auth?' + params)).toBe(
    true,
  );
  expect(allowedDestination('google', address)).toBe(false);
  expect(allowedDestination('custom:naver', address + '&redirect_uri=https://example.invalid')).toBe(
    false,
  );
  expect(allowedDestination('custom:naver', address.replace('https://', 'http://'))).toBe(false);
  expect(allowedDestination('custom:naver', address.replace('nid.naver.com', 'example.invalid'))).toBe(
    false,
  );
});
it('인증 오류를 구분하고 서버 응답 원문을 표시하지 않는다', () => {
  expect(emailAuthError({ code: 'email_address_not_authorized' })).toContain('발송 설정');
  expect(emailAuthError({ message: 'Email address not authorized' })).toContain('발송 설정');
  expect(emailAuthError({ status: 429 })).toContain('한도');
  expect(emailAuthError({ code: 'weak_password' })).toContain('비밀번호');
  expect(emailAuthError({ status: 500, message: 'private details' })).not.toContain('private details');
  expect(emailAuthError({ code: 'invalid_credentials' })).toBeUndefined();
});
it('로그인 요청은 열 분 동안만 유효하다', () => {
  const req = { created: 100, provider: 'kakao' as const, verifier: 'example' };
  expect(validAttempt(req, 101)).toBe(true);
  expect(validAttempt(req, 99)).toBe(false);
  expect(validAttempt(req, 600101)).toBe(false);
  expect(validAttempt({ ...req, verifier: '' }, 101)).toBe(false);
  expect(validAttempt(null, 101)).toBe(false);
});
const naverUser = {
  app_metadata: { provider: 'custom:naver' },
  id: '12345678-aaaa-bbbb-cccc-111111111111',
  email: 'test@example.invalid',
} as User;
const identity = {
  provider: 'naver', id: 'provider-id', identity_id: 'identity-id', user_id: naverUser.id,
};
it('네이버 별명을 우선하고 다른 공급자의 별명은 제외한다', () => {
  expect(accountLabel({ ...naverUser, user_metadata: { nickname: '  달\n  리기\u202e ' } })).toBe('달 리기');
  expect(accountLabel({ ...naverUser, app_metadata: { provider: 'naver' },
    user_metadata: { preferred_username: '새벽별' } })).toBe('새벽별');
  expect(accountLabel({ ...naverUser, identities: [
    { ...identity, provider: 'google', identity_data: { nickname: '다른 계정' } },
    { ...identity, identity_data: { response: { nickname: '봄날' } } },
  ], user_metadata: { preferred_username: '가을' } })).toBe('봄날');
  expect(accountLabel({ ...naverUser, identities: [
    { ...identity, provider: 'custom:naver', identity_data: { nickname: '하늘' } },
  ], user_metadata: { nickname: '구름' } })).toBe('하늘');
  expect(accountLabel({ ...naverUser, user_metadata: { nickname: '🌱'.repeat(40) } })).toBe('🌱'.repeat(32));
});
it('네이버 별명이 없으면 실명, 이메일, 식별자를 노출하지 않는다', () => {
  expect(accountLabel(naverUser)).toBe('네이버 계정');
  for (const preferred_username of [null, '  ', {}, naverUser.email, naverUser.id, identity.id,
    identity.identity_id, 'subject', 'provider', 'nested']) {
    expect(accountLabel({ ...naverUser, identities: [identity], user_metadata: {
      nickname: 42, preferred_username, name: '테스트', full_name: '실명', sub: 'subject',
      provider_id: 'provider', response: { id: 'nested' },
    } })).toBe('네이버 계정');
  }
});
it('다른 제공자의 계정 표시는 유지한다', () => {
  const u = { ...naverUser, app_metadata: { provider: 'kakao' }, user_metadata: { nickname: '별명' } };
  expect(accountLabel(u)).toBe('test@example.invalid');
  expect(accountLabel({ ...u, email: '' })).toBe('카카오 계정 · 12345678');
});
it('초대가 필요한 경우에만 가입 제한 안내를 표시한다', () => {
  expect(emailAuthError({ code: 'signup_disabled' })).toContain('초대');
  expect(emailAuthError({ message: 'Signups not allowed for this instance' })).toContain('초대');
  expect(emailAuthError({ status: 403, message: 'private details' })).toBeUndefined();
});
it.each([
  ['&error=access_denied', '', '취소'],
  ['&error=access_denied&error_code=signup_disabled', '', '초대'],
  ['', '#error=server_error&error_code=signup_disabled', '초대'],
])('소셜 로그인 오류 %s%s 처리 후 코드 교환 없이 주소와 대기 상태를 비운다', async (suffix, hash, expected) => {
  const replaceState = vi.fn(),
    removeItem = vi.fn(),
    request = vi.fn();
  vi.stubGlobal('window', {
    location: { search: '?records_login=1' + suffix, hash },
    history: { replaceState },
  });
  vi.stubGlobal('sessionStorage', {
    getItem: () => JSON.stringify({ provider: 'google', created: Date.now(), verifier: 'example' }),
    removeItem,
  });
  vi.stubGlobal('fetch', request);
  expect(await finishSocial()).toContain(expected);
  expect(request).not.toHaveBeenCalled();
  expect(replaceState).toHaveBeenCalledWith(null, '', '/#profile');
  expect(removeItem).toHaveBeenCalledOnce();
});
