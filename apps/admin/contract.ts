// KST calendar dates (YYYY-MM-DD), ISO timestamps, and counts. Never send record contents.
export type Member = { id: string; alias: string; provider: string; joinedAt: string; lastSeenAt: string | null; meals: number; workouts: number; status: 'active' | 'suspended' | 'deleted' };
export type Ticket = { id: string; type: 'deletion' | 'feedback'; memberId: string; message: string; createdAt: string; status: 'open' | 'resolved' };
export type Notice = { id: string; title: string; body: string; published: boolean; updatedAt: string };
export type Dashboard = {
  today: string;
  users: { total: number; today: number; week: number; inactive: number; providers: { name: string; count: number }[] };
  activity: { date: string; dau: number; meals: number; workouts: number }[]; // last 7 days, oldest first
  retention: { d1: { eligible: number; returned: number }; d7: { eligible: number; returned: number } };
  misses: { type: 'barcode' | 'search'; query: string; count: number }[];
  api: { requests: number; failures: number; errors: { at: string; endpoint: string; status: number }[] };
  members: Member[];
  tickets: Ticket[];
  notices: Notice[];
  audit: { at: string; actor: string; action: string; target: string }[];
};
export type Action =
  | { kind: 'suspend' | 'restore' | 'delete' | 'resolve'; id: string }
  | { kind: 'notice'; id?: string; title: string; body: string; published: boolean };
export type Snapshot = Dashboard & { actor: string; demo: boolean };
export interface AdminStore {
  dashboard(): Promise<Dashboard>;
  execute(action: Action, actor: string): Promise<void>;
}
