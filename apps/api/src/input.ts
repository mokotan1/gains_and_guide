import { ApiError, type LiftInput, type ProfileUpdate } from './contract.js';

export class ValidationError extends Error {
  constructor(readonly detail: object[]) {
    super('Invalid input');
  }
}

function invalid(name: string, input?: unknown, type = 'value_error', msg = 'Invalid value', ctx?: object): never {
  const source = ['limit', 'offset', 'recent_limit'].includes(name) ? 'query' : 'body';
  const loc = name === 'body' ? [source] : [source, name];
  throw new ValidationError([{ type, loc, msg, input, ctx }]);
}

function range(name: string, input: unknown, value: number, min: number, max: number) {
  if (value < min) invalid(name, input, 'greater_than_equal', 'Input should be greater than or equal to ' + min, { ge: min });
  if (value > max) invalid(name, input, 'less_than_equal', 'Input should be less than or equal to ' + max, { le: max });
}

export function integer(raw: string | undefined, name: string, fallback: number, min: number, max = Number.MAX_SAFE_INTEGER) {
  if (raw === undefined) return fallback;
  if (!/^[+-]?\d+$/.test(raw.trim())) invalid(name, raw, 'int_parsing', 'Input should be a valid integer, unable to parse string as an integer');
  const value = Number(raw);
  range(name, raw, value, min, max);
  return value;
}

export function seasonId(input: string | undefined) {
  if (!input) return undefined;
  const value = input.replace(/^urn:uuid:/, '').replace(/^\{(.*)\}$/, '$1');
  if (!/^(?:[a-f\d]{32}|[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12})$/i.test(value)) {
    throw new ApiError(400, 'invalid season_id');
  }
  return value;
}

function number(input: unknown, name: string) {
  if (typeof input === 'string' && /^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i.test(input.trim())) {
    input = Number(input);
  }
  if (typeof input !== 'number' || !Number.isFinite(input)) invalid(name, input);
  return input;
}

function flag(input: unknown, name: string) {
  if (input == null || typeof input === 'boolean') return input;
  if (typeof input === 'string' || typeof input === 'number') {
    if (/^(true|1|on|y|yes|t)$/i.test(String(input))) return true;
    if (/^(false|0|off|n|no|f)$/i.test(String(input))) return false;
  }
  return invalid(name, input, 'bool_parsing', 'Input should be a valid boolean, unable to interpret input');
}

export async function jsonBody(request: Request): Promise<Record<string, unknown>> {
  const media = request.headers.get('content-type')?.split(';')[0].trim().toLowerCase();
  if (media && media !== 'application/json' && !media.endsWith('+json')) invalid('body');
  const data: unknown = await request.json().catch(() => null);
  if (!data || typeof data !== 'object' || Array.isArray(data)) invalid('body');
  return data as Record<string, unknown>;
}

export function profileInput(body: Record<string, unknown>): ProfileUpdate {
  const alias = body.display_alias;
  if (alias != null && typeof alias !== 'string') invalid('display_alias', alias, 'string_type', 'Input should be a valid string');
  if (alias && [...alias].length > 24) {
    invalid('display_alias', alias, 'string_too_long', 'String should have at most 24 characters', { max_length: 24 });
  }
  const weight = body.body_weight_kg == null ? null : number(body.body_weight_kg, 'body_weight_kg');
  if (weight !== null) range('body_weight_kg', body.body_weight_kg, weight, 30, 250);
  return {
    display_alias: alias,
    competition_opted_in: flag(body.competition_opted_in, 'competition_opted_in'),
    leaderboard_opt_in: flag(body.leaderboard_opt_in, 'leaderboard_opt_in'),
    body_weight_kg: weight,
  };
}

export function liftInput(body: Record<string, unknown>): LiftInput {
  const { lift_type, session_date } = body;
  const missing = ['lift_type', 'weight_kg', 'reps'].filter(name => !Object.hasOwn(body, name));
  if (missing.length) throw new ValidationError(missing.map(name => ({
    type: 'missing', loc: ['body', name], msg: 'Field required', input: body,
  })));
  if (lift_type !== 'squat' && lift_type !== 'bench' && lift_type !== 'deadlift') {
    const expected = "'squat', 'bench' or 'deadlift'";
    invalid('lift_type', lift_type, 'enum', 'Input should be ' + expected, { expected });
  }
  const weight_kg = number(body.weight_kg, 'weight_kg');
  const reps = number(body.reps, 'reps');
  if (weight_kg <= 0) invalid('weight_kg', body.weight_kg, 'greater_than', 'Input should be greater than 0', { gt: 0 });
  range('weight_kg', body.weight_kg, weight_kg, 0, 500);
  if (!Number.isInteger(reps)) invalid('reps', body.reps, 'int_from_float', 'Input should be a valid integer, got a number with a fractional part');
  range('reps', body.reps, reps, 1, 12);
  if (session_date != null) {
    if (typeof session_date !== 'string' || !/^(?!0000)\d{4}-\d{2}-\d{2}$/.test(session_date)
        || !Number.isFinite(Date.parse(session_date))
        || new Date(session_date).toISOString().slice(0, 10) !== session_date) invalid('session_date', session_date);
  }
  return { lift_type, weight_kg, reps, session_date };
}

export function legacyAlias(body: Record<string, unknown>) {
  const alias = body.display_alias;
  if (!Object.hasOwn(body, 'display_alias')) return '';
  if (typeof alias !== 'string') invalid('display_alias', alias, 'string_type', 'Input should be a valid string');
  return alias;
}

export function legacyVisibility(body: Record<string, unknown>) {
  if (!Object.hasOwn(body, 'visible')) {
    throw new ValidationError([{ type: 'missing', loc: ['body', 'visible'], msg: 'Field required', input: body }]);
  }
  const visible = flag(body.visible, 'visible');
  if (visible == null) invalid('visible', visible, 'bool_type', 'Input should be a valid boolean');
  return visible;
}

export function legacyLiftFields(body: Record<string, unknown>) {
  const missing = ['lift_type', 'weight_kg', 'reps'].filter(name => !Object.hasOwn(body, name));
  if (missing.length) throw new ValidationError(missing.map(name => ({
    type: 'missing', loc: ['body', name], msg: 'Field required', input: body,
  })));
  const { lift_type, session_date } = body;
  if (typeof lift_type !== 'string') invalid('lift_type', lift_type, 'string_type', 'Input should be a valid string');
  const weight_kg = number(typeof body.weight_kg === 'boolean' ? Number(body.weight_kg) : body.weight_kg, 'weight_kg');
  if (weight_kg <= 0) invalid('weight_kg', body.weight_kg, 'greater_than', 'Input should be greater than 0', { gt: 0 });
  const reps = number(typeof body.reps === 'boolean' ? Number(body.reps) : body.reps, 'reps');
  if (!Number.isInteger(reps)) invalid('reps', body.reps, 'int_from_float', 'Input should be a valid integer, got a number with a fractional part');
  range('reps', body.reps, reps, 1, 20);
  if (session_date != null && typeof session_date !== 'string') {
    invalid('session_date', session_date, 'string_type', 'Input should be a valid string');
  }
  return { lift_type, weight_kg, reps, session_date };
}

export function legacySessionDate(raw: string | null | undefined) {
  if (!raw) return null;
  let value = raw.replace(/^(\d{4})(\d{2})(\d{2})$/, '$1-$2-$3');
  const week = /^(\d{4})(-?)W(\d{2})(?:\2([1-7]))?$/.exec(raw);
  if (week && week[1] !== '0000') {
    const [, year, , isoWeek, weekday = '1'] = week;
    const january4 = new Date(`${year}-01-04T00:00:00Z`);
    january4.setUTCDate(4 - (january4.getUTCDay() + 6) % 7 + (Number(isoWeek) - 1) * 7);
    const thursday = new Date(january4);
    thursday.setUTCDate(january4.getUTCDate() + 3);
    if (Number(isoWeek) > 0 && thursday.getUTCFullYear() === Number(year)) {
      january4.setUTCDate(january4.getUTCDate() + Number(weekday) - 1);
      value = january4.toISOString().slice(0, 10);
    }
  }
  if (!/^(?!0000)\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new ApiError(400, `Invalid isoformat string: '${raw}'`);
  }
  const parsed = new Date(value);
  if (Number(value.slice(5, 7)) < 1 || Number(value.slice(5, 7)) > 12) {
    throw new ApiError(400, 'month must be in 1..12');
  }
  if (!Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== value) {
    throw new ApiError(400, 'day is out of range for month');
  }
  return value;
}
