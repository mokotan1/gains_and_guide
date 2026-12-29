import { createHash, timingSafeEqual } from 'node:crypto';

const digest = (value: string) => createHash('sha256').update(value).digest();

export function createDemoAuth(password: string | undefined) {
  if (!password || !/^[\x21-\x7e]{24,128}$/.test(password)) {
    throw new Error('ADMIN_DEMO_PASSWORD에 24~128자 길이의 공백 없는 임시 비밀번호를 설정해주세요.');
  }
  const expected = digest(`admin:${password}`);
  return async (request: Request) => {
    const auth = request.headers.get('Authorization');
    const credentials = auth && /^Basic ([A-Za-z0-9+/]{1,180}={0,2})$/i.exec(auth);
    if (!credentials) return null;
    const decoded = Buffer.from(credentials[1], 'base64').toString('utf8');
    return timingSafeEqual(digest(decoded), expected) ? 'admin' : null;
  };
}
