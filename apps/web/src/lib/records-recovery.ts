import { createClient } from '@supabase/supabase-js';
import { project, publishableKey, previewMode } from './records-target';

// Only a PKCE verifier crosses tabs. The recovery session cannot start a records feed.
const key = 'gg-recovery-' + project;
function recoveryClient() {
  if (previewMode) throw Error('Records unavailable in preview');
  const memory = new Map<string, string>();
  const storageKey = crypto.randomUUID();
  const verifierKey = storageKey + '-code-verifier';
  return createClient(project, publishableKey, {
    auth: {
      flowType: 'pkce', persistSession: true, autoRefreshToken: false,
      detectSessionInUrl: false, storageKey,
      storage: {
        getItem(k) {
          if (k !== verifierKey) return memory.get(k) ?? null;
          const raw = localStorage.getItem(key);
          if (!raw) return null;
          const { value, expires } = JSON.parse(raw);
          // Supabase serializes the verifier as a JSON string before calling storage.
          const verifier: unknown = JSON.parse(value);
          if (typeof verifier === 'string' && verifier.endsWith('/recovery') && expires > Date.now()) return value;
          localStorage.removeItem(key);
          return null;
        },
        setItem(k, value) {
          if (k === verifierKey) localStorage.setItem(key, JSON.stringify({ value, expires: Date.now() + 3600000 }));
          else memory.set(k, value);
        },
        removeItem(k) {
          if (k === verifierKey) localStorage.removeItem(key);
          else memory.delete(k);
        },
      },
    },
  }).auth;
}

let recovery: ReturnType<typeof recoveryClient> | undefined;
export async function requestReset(email: string) {
  recovery ??= recoveryClient();
  const {error} = await recovery.resetPasswordForEmail(email, {
    redirectTo: window.location.origin + '/?records_recovery=1',
  });
  if (error) throw error;
}

export async function acceptReset(code: string) {
  if (!code.trim() || code.length > 1024 || !localStorage.getItem(key)) throw Error();
  recovery ??= recoveryClient();
  const {data,error} = await recovery.exchangeCodeForSession(code);
  if (error || !data.session) throw Error();
  return data.user.email;
}

export async function changePassword(password: string) {
  if (!recovery || password.length < 8) throw Error();
  const {error} = await recovery.updateUser({password});
  if (error) throw error;
  await recovery.signOut({scope: 'local'}).catch(() => {});
  recovery = undefined;
}
