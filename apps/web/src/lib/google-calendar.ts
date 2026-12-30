// Public web client ID, shared with Google sign-in. Calendar access is requested separately.
const clientId = '596553737786-cefnm3nlp7q0fp6hdc930sdqtpedt6is.apps.googleusercontent.com';
const scopes = ['calendar.calendarlist.readonly','calendar.events.readonly']
  .map(scope => 'https://www.googleapis.com/auth/' + scope);
type GoogleIdentity = {
  initTokenClient(options: {
    client_id: string; scope: string; include_granted_scopes: boolean;
    callback: (data: {access_token?: string; scope?: string; error?: string}) => void;
    error_callback: () => void;
  }): {requestAccessToken(): void};
};
function identity() {
  return (window as Window & { google?: { accounts?: { oauth2?: GoogleIdentity } } }).google?.accounts?.oauth2;
}

let loading: Promise<void> | undefined;
export function prepareGoogle() {
  if (identity()) return Promise.resolve();
  if (!loading) loading = new Promise<void>((resolve,reject) => {
    const script = document.createElement('script');
    script.src = 'https://accounts.google.com/gsi/client';
    script.async = true;
    script.referrerPolicy = 'strict-origin';
    const fail = () => { script.remove(); loading = undefined; reject(Error()); };
    script.onload = () => identity() ? resolve() : fail();
    script.onerror = fail;
    document.head.append(script);
  });
  return loading;
}

export function requestCalendarAccess() {
  return new Promise<string>((resolve,reject) => {
    const api = identity();
    if (!api) return reject(Error('Google 연결을 준비하지 못했어요.'));
    api.initTokenClient({
      client_id:clientId, scope:scopes.join(' '), include_granted_scopes:false,
      callback(data) {
        if (data.error || !data.access_token || !scopes.every(s => data.scope?.split(' ').includes(s)))
          return reject(Error('캘린더 목록과 일정 읽기 권한이 모두 필요해요.'));
        resolve(data.access_token);
      },
      error_callback: () => reject(Error('Google 연결을 취소했거나 팝업이 차단됐어요.')),
    }).requestAccessToken();
  });
}
