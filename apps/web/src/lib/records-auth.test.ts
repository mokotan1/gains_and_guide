import { afterEach, expect, it, vi } from 'vitest';
import type { User } from '@supabase/supabase-js';
import { accountLabel, allowedDestination, configuredProviders, finishSocial, validAttempt } from './records-auth';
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
  const address = 'https://nid.naver.com/oauth2/authorize?' + params;
  expect(allowedDestination('custom:naver', address)).toBe(true);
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
it('로그인 요청은 열 분 동안만 유효하다', () => {
  const req = { created: 100, provider: 'kakao' as const, verifier: 'example' };
  expect(validAttempt(req, 101)).toBe(true);
  expect(validAttempt(req, 99)).toBe(false);
  expect(validAttempt(req, 600101)).toBe(false);
  expect(validAttempt({ ...req, verifier: '' }, 101)).toBe(false);
  expect(validAttempt(null, 101)).toBe(false);
});
it('이메일이 없는 계정도 같은 제공자의 다른 계정과 구분한다', () => {
  const u = {
    app_metadata: { provider: 'custom:naver' },
    id: '12345678-aaaa-bbbb-cccc-111111111111',
  } as User;
  expect(accountLabel(u)).toBe('네이버 계정 · 12345678');
  expect(accountLabel({ ...u, email: 'test@example.invalid' })).toBe('test@example.invalid');
});
it('사용자가 취소하면 코드 교환 없이 주소와 대기 상태를 비운다', async () => {
  const replaceState = vi.fn(),
    removeItem = vi.fn(),
    request = vi.fn();
  vi.stubGlobal('window', {
    location: { search: '?records_login=1&error=access_denied', hash: '' },
    history: { replaceState },
  });
  vi.stubGlobal('sessionStorage', {
    getItem: () => JSON.stringify({ provider: 'google', created: Date.now(), verifier: 'example' }),
    removeItem,
  });
  vi.stubGlobal('fetch', request);
  expect(await finishSocial()).toContain('취소');
  expect(request).not.toHaveBeenCalled();
  expect(replaceState).toHaveBeenCalledWith(null, '', '/#profile');
  expect(removeItem).toHaveBeenCalledOnce();
});
