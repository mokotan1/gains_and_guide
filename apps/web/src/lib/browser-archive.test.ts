import { afterEach, expect, it, vi } from 'vitest';
import { browserArchive } from './browser-archive';
import { recordsDatabaseName } from './records-target';

afterEach(() => { vi.unstubAllGlobals(); });

it('reads only the three environment-specific databases and aborts creation of missing stores', async () => {
  const abort = vi.fn();
  const open = vi.fn(() => {
    const request = { transaction: { abort }, error: { name: 'AbortError' } } as unknown as IDBOpenDBRequest;
    queueMicrotask(() => {
      request.onupgradeneeded!({ oldVersion: 0 } as IDBVersionChangeEvent);
      request.onerror!(new Event('error'));
    });
    return request;
  });
  vi.stubGlobal('indexedDB', { open });
  expect(await browserArchive()).toEqual({
    history: [], drafts: [], cardio: [], entries: [], days: [], prefs: [], products: [], bodies: [], favorites: [],
  });
  expect(open.mock.calls).toEqual(['local', 'diary', 'cardio'].map(part =>
    [recordsDatabaseName('gains-guide-' + part + '-v1')]));
  expect(abort).toHaveBeenCalledTimes(3);
});

it('does not report an empty export when browser storage is unavailable', async () => {
  vi.stubGlobal('indexedDB', { open() { throw Error('denied'); } });
  await expect(browserArchive()).rejects.toThrow('denied');
});
