import { dayKey, shiftDay } from './nutrition';
import { newSet, type Exercise, type Movement } from './workout';

export type CalendarEvent = { uid: string; date: string; start: string; title: string; notes: string };
export type Calendar = { id: string; summary: string; primary?: boolean };
type Entry = {
  id: string; iCalUID?: string; summary?: string; description?: string; status?: string;
  start: { date?: string; dateTime?: string };
  originalStartTime?: { date?: string; dateTime?: string };
};

export function bounds(from: string, to: string) {
  const start = new Date(from + 'T00:00:00');
  const end = new Date(to + 'T00:00:00');
  if (!from || !to || dayKey(start) !== from || dayKey(end) !== to ||
      to < from || to > shiftDay(from, 92)) throw Error('조회 기간을 1~93일로 설정하세요.');
  end.setDate(end.getDate() + 1);
  return { timeMin: start.toISOString(), timeMax: end.toISOString() };
}

async function list<T>(path: string, params: Record<string, string>, token: string, signal: AbortSignal) {
  const items: T[] = [];
  const q = new URLSearchParams({ ...params, maxResults: '250' });
  for (let i = 0; i < 20; i++) {
    const response = await fetch('https://www.googleapis.com/calendar/v3/' + path + '?' + q, {
      signal: AbortSignal.any([signal, AbortSignal.timeout(15000)]), redirect: 'error',
      headers: { Authorization: 'Bearer ' + token }, credentials: 'omit', referrerPolicy: 'no-referrer',
    });
    if (!response.ok) throw Error(response.status === 401 ? '연결이 만료됐어요. 다시 연결하세요.'
      : '캘린더를 읽지 못했어요. Google 읽기 권한과 Calendar API 설정을 확인하세요.');
    const data: {items?: T[]; nextPageToken?: string} = await response.json();
    items.push(...(data.items ?? []));
    if (items.length > 500) break;
    if (!data.nextPageToken) return items;
    q.set('pageToken', data.nextPageToken);
  }
  throw Error('한 번에 500개까지 읽을 수 있어요. 조회 범위를 줄여 주세요.');
}

export function calendars(token: string, signal: AbortSignal) {
  return list<Calendar>('users/me/calendarList', {
    minAccessRole: 'reader', fields: 'nextPageToken,items(id,summary,primary)',
  }, token, signal);
}

export async function events(token: string, id: string, from: string, to: string, signal: AbortSignal) {
  const entries = await list<Entry>('calendars/' + encodeURIComponent(id) + '/events', {
    ...bounds(from, to), singleEvents: 'true', orderBy: 'startTime',
    fields: 'nextPageToken,items(id,iCalUID,summary,description,status,start,originalStartTime)',
  }, token, signal);
  return entries.flatMap(row => {
    if (row.status === 'cancelled' || !row.start) return [];
    const start = row.start.dateTime ?? row.start.date + 'T12:00:00';
    const date = dayKey(new Date(start));
    const occurrence = row.originalStartTime;
    const uid = JSON.stringify([row.iCalUID || row.id, occurrence?.date ?? occurrence?.dateTime]);
    return date >= from && date <= to ? [{uid, date, start, title: row.summary || '제목 없음',
      notes: (row.description ?? '').replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]*>/g, '')}] : [];
  });
}

// Read plain, non-recurring Google exports. Never interpret HTML or fetch linked files.
export function readIcs(text: string, from: string, to: string) {
  bounds(from, to);
  if (!text.includes('BEGIN:VCALENDAR')) throw Error('올바른 캘린더 파일을 선택하세요.');
  const rows: CalendarEvent[] = [];
  let skipped = 0;
  for (const part of text.replace(/\r?\n[ \t]/g, '').split('BEGIN:VEVENT').slice(1)) {
    const lines = part.split(/END:VEVENT|BEGIN:VALARM/)[0].split(/\r?\n/);
    const value = (key: string) => lines.find(l => l.startsWith(key + ':') || l.startsWith(key + ';'))
      ?.replace(/^[^:]+:/, '').replace(/\\([nN,;\\])/g, (_, c) => /[nN]/.test(c) ? '\n' : c) ?? '';
    if (value('STATUS') === 'CANCELLED') continue;
    const raw = value('DTSTART');
    const zone = lines.find(l => l.startsWith('DTSTART;'))?.match(/TZID=([^;:]+)/)?.[1];
    const match = /^(\d{4})(\d\d)(\d\d)(?:T(\d\d)(\d\d)(\d\d)(Z)?)?$/.exec(raw);
    if (!match || !value('UID') || value('RRULE') || value('RECURRENCE-ID') || value('RDATE') ||
        (zone && zone !== Intl.DateTimeFormat().resolvedOptions().timeZone && zone !== 'Asia/Seoul')) {
      skipped++;
      continue;
    }
    const [, y, m, d, h = '12', min = '00', s = '00', z] = match;
    const start = y+'-'+m+'-'+d+'T'+h+':'+min+':'+s+(z || (zone === 'Asia/Seoul' ? '+09:00' : ''));
    const date = dayKey(new Date(start));
    if (date < from || date > to) continue;
    rows.push({uid: JSON.stringify([value('UID'), null]), start, date,
      title: value('SUMMARY') || '제목 없음', notes: value('DESCRIPTION')});
    if (rows.length > 500) throw Error('일정이 500개를 넘어요. 조회 기간을 줄여 주세요.');
  }
  return { rows: rows.sort((a,b) => Date.parse(a.start) - Date.parse(b.start)), skipped };
}

// Keep raw event identifiers out of browser storage and record transfers.
export async function sessionId(uid: string) {
  const bytes = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode('gg-calendar:'+uid)));
  bytes[6] = (bytes[6] & 15) | 128;
  bytes[8] = (bytes[8] & 63) | 128;
  const hex = Array.from(bytes.slice(0,16), b => b.toString(16).padStart(2,'0')).join('');
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}

export function parseExercises(event: CalendarEvent, catalog: Exercise[]) {
  const normalize = (s: string) => s.toLowerCase().replace(/\s/g,'');
  const aliases: Record<string,string> = {
    'Barbell Squat':'스쿼트', 'Barbell Bench Press - Medium Grip':'벤치프레스', 'Barbell Deadlift':'데드리프트',
  };
  const index = catalog.map(x => ({x, names: [normalize(x.name),normalize(x.id),aliases[x.id]]}));
  const result: Movement[] = [];
  for (const raw of (event.title+'\n'+event.notes).slice(0,12000).split(/[\n;]/).slice(0,100)) {
    const line = normalize(raw);
    const candidates = index.flatMap(({x,names}) => names.filter(n => n && line.includes(n)).map(n => ({x,n})));
    const hit = candidates.sort((a,b) => b.n.length - a.n.length)[0];
    if (!hit) continue;
    const sets = [];
    const suffix = line.slice(line.indexOf(hit.n)+hit.n.length).replace(/[×*]/g,'x');
    for (const part of suffix.split('/').slice(0,30)) {
      const kg = part.match(/(\d+(?:\.\d+)?)kg/);
      const body = part.replace(/\d+(?:\.\d+)?kgx?/, '').replace(/^[:\-]/,'');
      const pair = /^(\d+(?:\.\d+)?)(x|세트)(\d+)(?:회)?$/.exec(body);
      const countFirst = pair && (kg || pair[2] === '세트' || Number(pair[1]) <= 10);
      const count = countFirst ? Number(pair[1]) : 1;
      const reps = pair?.[3] ?? /^(\d+)회?$/.exec(body)?.[1] ?? '';
      if (count < 1 || count > 30 || !Number.isInteger(count)) continue;
      for (let i=0; i<count && sets.length<30; i++)
        sets.push({...newSet(), kg: kg?.[1] ?? (!countFirst && pair ? pair[1] : ''), reps});
    }
    result.push({...hit.x,key:crypto.randomUUID(),sets:sets.length ? sets : [newSet()]});
    if (result.length >= 30) break;
  }
  return result;
}
