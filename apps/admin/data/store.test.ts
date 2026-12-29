import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { AdminActionError, createDemoStore } from './store.ts';

let now = new Date('2026-12-28T15:01:00Z'); // Tuesday 00:01 KST
let store: Awaited<ReturnType<typeof createDemoStore>>;

before(async () => { store = await createDemoStore(() => now); });
after(async () => { await store?.close(); });

test('uses KST midnight, Monday week start and distinct record writers', async () => {
  const snapshot = await store.dashboard();
  assert.equal(snapshot.today, '2026-12-29');
  assert.deepEqual(snapshot.users, {
    total: 12, today: 2, week: 3, inactive: 3,
    providers: [{ name: '구글', count: 5 }, { name: '카카오', count: 4 }, { name: '애플', count: 3 }],
  });
  assert.equal(snapshot.activity.length, 7);
  assert.equal(snapshot.activity[0].date, '2026-12-23');
  assert.deepEqual(snapshot.activity.at(-1), { date: '2026-12-29', dau: 6, meals: 5, workouts: 3 });
  assert.deepEqual(snapshot.retention, { d1: { eligible: 9, returned: 6 }, d7: { eligible: 4, returned: 3 } });
  try {
    now = new Date('2026-12-29T15:00:00Z');
    const nextDay = await store.dashboard();
    assert.equal(nextDay.today, '2026-12-30');
    assert.deepEqual(nextDay.activity.at(-1), { date: '2026-12-30', dau: 0, meals: 0, workouts: 0 });
    assert.deepEqual(nextDay.retention, { d1: { eligible: 10, returned: 7 }, d7: { eligible: 5, returned: 4 } });
  } finally {
    now = new Date('2026-12-28T15:01:00Z');
  }
});

test('aggregates food misses and API requests in the latest 24 hours', async () => {
  const snapshot = await store.dashboard();
  assert.equal(snapshot.misses.filter(row => row.type === 'barcode').reduce((sum, row) => sum + row.count, 0), 9);
  assert.equal(snapshot.misses.filter(row => row.type === 'search').reduce((sum, row) => sum + row.count, 0), 16);
  assert.equal(snapshot.api.requests, 236);
  assert.equal(snapshot.api.failures, 5);
  assert.deepEqual(snapshot.api.errors.map(row => row.status), [503, 500, 502]);
});

test('atomically audits account updates, prevents restoring deleted accounts and resolves deletion requests', async () => {
  const actor = '테스트 관리자';
  await assert.rejects(store.execute({ kind: 'resolve', id: 'demo-request-1' }, actor),
    (error: unknown) => error instanceof AdminActionError && error.status === 409);
  await assert.rejects(Reflect.apply(store.execute, undefined, [{ kind: 'delete', id: 'demo-on' }, null]));
  const rolledBack = await store.dashboard();
  assert.equal(rolledBack.members.find(row => row.id === 'demo-on')?.status, 'active');
  assert.equal(rolledBack.tickets.find(row => row.id === 'demo-request-1')?.status, 'open');
  assert.deepEqual(rolledBack.audit, []);

  await store.execute({ kind: 'suspend', id: 'demo-on' }, actor);
  assert.equal((await store.dashboard()).members.find(row => row.id === 'demo-on')?.status, 'suspended');
  await store.execute({ kind: 'restore', id: 'demo-on' }, actor);
  await store.execute({ kind: 'delete', id: 'demo-on' }, actor);
  await store.execute({ kind: 'delete', id: 'demo-on' }, actor);
  await assert.rejects(store.execute({ kind: 'restore', id: 'demo-on' }, actor),
    (error: unknown) => error instanceof AdminActionError && error.status === 409);

  const snapshot = await store.dashboard();
  assert.equal(snapshot.members.find(row => row.id === 'demo-on')?.status, 'deleted');
  assert.equal(snapshot.tickets.find(row => row.id === 'demo-request-1')?.status, 'resolved');
  assert.deepEqual(snapshot.audit.map(row => [row.action, row.actor, row.target]), [
    ['delete', actor, 'demo-on'], ['restore', actor, 'demo-on'], ['suspend', actor, 'demo-on'],
  ]);
});

test('creates and edits notices, resolves feedback and rejects missing identifiers', async () => {
  const actor = '데모 운영자';
  const title = "파일럿 '공지'; select 1";
  await store.execute({ kind: 'notice', title, body: '초안', published: false }, actor);
  const draft = (await store.dashboard()).notices.find(row => row.title === title);
  assert.ok(draft);
  assert.equal(draft.published, false);
  await store.execute({ kind: 'notice', id: draft.id, title, body: '게시 내용', published: true }, actor);
  await store.execute({ kind: 'resolve', id: 'demo-request-2' }, actor);
  await store.execute({ kind: 'resolve', id: 'demo-request-2' }, actor);
  await assert.rejects(store.execute({ kind: 'suspend', id: "' or 1=1 --" }, actor),
    (error: unknown) => error instanceof AdminActionError && error.status === 404);

  const snapshot = await store.dashboard();
  const published = snapshot.notices.find(row => row.id === draft.id);
  assert.equal(published?.body, '게시 내용');
  assert.equal(published?.published, true);
  assert.equal(snapshot.tickets.find(row => row.id === 'demo-request-2')?.status, 'resolved');
  assert.deepEqual(snapshot.audit.slice(0, 3).map(row => [row.action, row.target]), [
    ['resolve', 'demo-request-2'], ['notice', draft.id], ['notice', draft.id],
  ]);
});
