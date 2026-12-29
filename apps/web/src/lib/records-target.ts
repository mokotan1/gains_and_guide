// Only an explicit personal build can read the original browser databases.
// An offline or misconfigured local server must never route to the cloud.
export const localRecordsMode = process.env.NEXT_PUBLIC_RECORDS_TARGET !== 'personal';
export const previewMode = process.env.NEXT_PUBLIC_RECORDS_TARGET === 'preview';
export const project = localRecordsMode
  ? 'http://127.0.0.1:55321'
  : 'https://ckueipwreznrmwiuuegk.supabase.co';
export const publishableKey = localRecordsMode
  ? 'local-records-only'
  : 'sb_publishable_wjhbAN36exZuDnLA_fRY9w_axFSj08o';
export function recordsDatabaseName(name: string) {
  return localRecordsMode ? name + '-test' : name;
}
