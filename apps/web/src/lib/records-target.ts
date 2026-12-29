// Only an explicit personal build can read the original browser databases.
// An offline or misconfigured local server must never route to the cloud.
const hosted = process.env.NEXT_PUBLIC_RECORDS_TARGET === 'personal';
export const localRecordsMode = !hosted && process.env.NEXT_PUBLIC_RECORDS_TARGET !== 'worker';
export const previewMode = process.env.NEXT_PUBLIC_RECORDS_TARGET === 'preview';
export const apiOrigin = previewMode ? '' : process.env.NEXT_PUBLIC_GG_API_ORIGIN ?? '';
export const project = apiOrigin || (!hosted
  ? 'http://127.0.0.1:55321'
  : 'https://ckueipwreznrmwiuuegk.supabase.co');
export const publishableKey = apiOrigin ? 'worker-client' : !hosted
  ? 'local-records-only'
  : 'sb_publishable_wjhbAN36exZuDnLA_fRY9w_axFSj08o';
export function recordsDatabaseName(name: string) {
  return localRecordsMode ? name + '-test' : name;
}
