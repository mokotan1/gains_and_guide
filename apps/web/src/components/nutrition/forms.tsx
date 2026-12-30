import { useState, type ReactNode } from 'react';
import * as Dialog from '@radix-ui/react-dialog';
import { Calculator, Check, X } from 'lucide-react';
import { Button } from '@/components/ui/button';
import {
  amount,
  bmr,
  dayKey,
  energy,
  fmt,
  inRange,
  targetDeficit,
  type Activity,
  type Body,
  type Settings,
} from '@/lib/nutrition';
import { explain, saveDay, saveSettings, type DiaryData } from '@/lib/diary';
import { captureAutoSend } from '@/lib/auto-send';

export function Sheet({
  title,
  children,
  close,
}: {
  title: string;
  children: ReactNode;
  close: () => void;
}) {
  return (
    <Dialog.Root
      open
      onOpenChange={(v) => {
        if (!v) close();
      }}
    >
      <Dialog.Portal>
        <Dialog.Overlay className="fixed inset-0 z-30 bg-[#0c2424]/50" />
        <Dialog.Content className="diary-sheet" aria-describedby={undefined}>
          <div className="sheet-header">
            <Dialog.Title>{title}</Dialog.Title>
            <Dialog.Close aria-label="닫기">
              <X size={22} />
            </Dialog.Close>
          </div>
          <div className="sheet-scroll">{children}</div>
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  );
}

export function Field({
  label,
  unit,
  value,
  change,
  placeholder,
  required = false,
  integer = false,
}: {
  label: string;
  unit?: string;
  value: string;
  change: (v: string) => void;
  placeholder?: string;
  required?: boolean;
  integer?: boolean;
}) {
  return (
    <label className="diary-field">
      {label}
      <span>
        <input
          aria-label={label}
          value={value}
          onChange={(e) => change(e.target.value)}
          inputMode={integer ? 'numeric' : 'decimal'}
          placeholder={placeholder ?? (required ? '입력' : '선택')}
          required={required}
          maxLength={12}
          autoComplete="off"
        />
        {unit && <small>{unit}</small>}
      </span>
    </label>
  );
}

export const bodyLabels = {
  heightWeight: '키·체중으로 추정',
  bodyFatPercent: '체지방률',
  fatFreeMass: '제지방량',
  measuredBmr: '기초대사량 직접 입력',
  weightOnly: '체중·골격근량만 기록',
};
export const modeLabels = {
  expenditureMinusDeficit: '총 소모 − 적자',
  fixed: '고정 목표',
  fixedPlusExercise: '고정 목표 + 운동',
};
const str = (v?: number) => (v === undefined ? '' : String(v));
export function CalculatorSheet({
  data,
  sets,
  close,
}: {
  data: DiaryData;
  sets: number;
  close: () => void;
}) {
  const [initial] = useState(data);
  const { date, prefs } = initial;
  const previous = initial.bodies[0];
  const [method, setMethod] = useState<Body['kind']>(previous?.kind ?? 'heightWeight');
  const [changeBody, setChangeBody] = useState(false);
  const [details, setDetails] = useState({
    weight: str(previous?.weight),
    muscle: str(previous?.muscle),
    height: str(previous?.height),
    age: str(previous?.age),
    sex: previous?.sex ?? '',
    value: str(previous?.value),
    fixed: str(prefs.settings.fixed),
    deficit: str(prefs.settings.deficit),
  });
  const [mode, setMode] = useState(prefs.settings.mode);
  const [factor, setFactor] = useState(prefs.settings.factor);
  const [error, report] = useState('');
  const [busy, setBusy] = useState(false);
  const body: Body | undefined = method
    ? {
        date,
        kind: method,
        weight: amount(details.weight),
        muscle: amount(details.muscle),
        ...(method === 'heightWeight'
          ? {
              height: amount(details.height),
              age: amount(details.age),
              sex: (details.sex as Body['sex']) || undefined,
            }
          : method === 'weightOnly'
            ? {}
            : { value: amount(details.value) }),
      }
    : undefined;
  const deficit = targetDeficit(details.deficit, mode, prefs.settings.deficit);
  const settings: Settings = {
    mode,
    factor,
    deficit: deficit ?? prefs.settings.deficit,
    fixed: amount(details.fixed),
  };
  const validBody =
    body &&
    (method === 'weightOnly'
      ? (body.weight !== undefined || body.muscle !== undefined) &&
        [body.weight, body.muscle].every((x) => x === undefined || inRange(x, 0.01, 1000)) &&
        !(body.weight && body.muscle && body.muscle > body.weight)
      : bmr(body) !== undefined) &&
    (body.weight === undefined || body.weight <= 1000) &&
    (body.muscle === undefined || body.muscle <= 1000) &&
    (body.height === undefined || body.height <= 300) &&
    (body.age === undefined || body.age <= 150);
  const goodSettings =
    (settings.fixed === undefined
      ? mode === 'expenditureMinusDeficit'
      : Number.isInteger(settings.fixed) && inRange(settings.fixed, 1, 1000000)) &&
    deficit !== undefined;
  const preview = energy(
    validBody ? body : undefined,
    settings,
    initial.day.activity,
    sets,
    0,
    date,
    new Date(),
    initial.day.activity.fastingWeight ?? body?.weight ?? initial.bodies.find((m) => m.weight)?.weight,
  );
  function field(
    key: keyof typeof details,
    label: string,
    unit: string,
    required = false,
    integer = false,
  ) {
    return (
      <Field
        key={key}
        label={label}
        unit={unit}
        required={required && (key === 'fixed' || key === 'deficit' || changeBody)}
        placeholder={required ? '입력' : '선택'}
        integer={integer}
        value={details[key]}
        change={(v) => {
          if (key !== 'fixed' && key !== 'deficit') setChangeBody(true);
          setDetails({ ...details, [key]: v });
          report('');
        }}
      />
    );
  }
  const future = date > dayKey();
  async function submit() {
    if (busy) return;
    if ((changeBody || (!previous && !settings.fixed)) && !validBody)
      return report(
        '측정값을 확인해 주세요. 키·체중 계산은 만 19세 이상이며, 골격근량과 제지방량은 체중 이하여야 해요.',
      );
    if (deficit === undefined) return report('칼로리 적자는 0~1,000 kcal 사이의 정수로 입력해 주세요.');
    if (!goodSettings) return report('고정 목표는 1~1,000,000 kcal 사이의 정수로 입력해 주세요.');
    setBusy(true);
    try {
      const send = captureAutoSend();
      await saveSettings(
        { version: prefs.version, settings },
        !future && validBody && body && (changeBody || !previous)
          ? { ...body, version: previous?.date === date ? previous.version : 0 }
          : undefined,
      );
      const goal = { kind: 'goal', id: 'goal', date: '1970-01-01' } as const;
      send({ ...goal, version: prefs.version + 1, data: settings },
        { ...goal, version: prefs.version, data: prefs.settings });
      close();
    } catch (e) {
      report(explain(e));
      setBusy(false);
    }
  }
  return (
    <Sheet title="기초대사량 계산기" close={close}>
      <form
        className="diary-form"
        onSubmit={(e) => {
          e.preventDefault();
          void submit();
        }}
      >
        <div className="preview-metrics">
          <div>
            기초대사량
            <strong>
              {preview.resting === undefined ? '—' : fmt(preview.resting, 0)} <small>kcal</small>
            </strong>
          </div>
          <div>
            하루 섭취 목표
            <strong>
              {!goodSettings || preview.target === undefined ? '—' : fmt(preview.target)}{' '}
              <small>kcal</small>
            </strong>
          </div>
        </div>
        <div>
          <h3>
            체성분 <small>{date}</small>
          </h3>
          <p className="hint">
            {future
              ? '미래 날짜에는 섭취 목표만 수정할 수 있어요.'
              : previous && previous.date !== date
                ? previous.date + ' 측정값을 불러왔어요. 변경한 값은 선택일에 저장해요.'
                : '측정값은 이 날짜부터 다음 측정 전까지 적용돼요.'}
          </p>
        </div>
        <fieldset disabled={future} className="diary-form">
          <label className="diary-field">
            계산 방식
            <select
              value={method}
              onChange={(e) => {
                setMethod(e.target.value as Body['kind']);
                setChangeBody(true);
                setDetails({ ...details, value: '' });
                report('');
              }}
            >
              {Object.entries(bodyLabels).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </label>
          <div className="field-pair">
            {field('weight', '체중', 'kg', method === 'heightWeight' || method === 'bodyFatPercent')}
            {field('muscle', '골격근량', 'kg')}
            {method === 'heightWeight' && (
              <>
                {field('height', '키', 'cm', true)}
                {field('age', '만 나이', '세', true, true)}
                <div className="span-all option-row">
                  {(['male', 'female'] as const).map((sex) => (
                    <button
                      type="button"
                      key={sex}
                      aria-pressed={details.sex === sex}
                      onClick={() => {
                        setChangeBody(true);
                        setDetails({ ...details, sex });
                        report('');
                      }}
                    >
                      {sex === 'male' ? '남성 기준' : '여성 기준'}
                    </button>
                  ))}
                </div>
              </>
            )}
            {method && method !== 'heightWeight' && method !== 'weightOnly' && (
              <div className="span-all">
                {field(
                  'value',
                  bodyLabels[method],
                  method === 'bodyFatPercent' ? '%' : method === 'fatFreeMass' ? 'kg' : 'kcal',
                  true,
                )}
              </div>
            )}
          </div>
          {method === 'heightWeight' && <p className="hint">만 19세 이상 · Mifflin–St Jeor 계산식</p>}
        </fieldset>
        <hr />
        <h3>
          섭취 목표 <small>모든 날짜에 적용</small>
        </h3>
        <label className="diary-field">
          목표 방식
          <select
            value={mode}
            onChange={(e) => {
              setMode(e.target.value as Settings['mode']);
              report('');
            }}
          >
            {Object.entries(modeLabels).map(([k, v]) => (
              <option key={k} value={k}>
                {v}
              </option>
            ))}
          </select>
        </label>
        <div className="field-pair">
          {field('fixed', '고정 목표', 'kcal', mode !== 'expenditureMinusDeficit', true)}
          {mode === 'expenditureMinusDeficit' && field('deficit', '칼로리 적자', 'kcal', true, true)}
        </div>
        {mode === 'expenditureMinusDeficit' && (
          <p className="hint">
            총 소모에서 적자를 뺀 값에 기초대사량 하한을 적용해요. 기초대사량을 모르면 고정 목표를
            사용해요.
          </p>
        )}
        <label className="diary-field">
          생활 활동 계수
          <select value={factor} onChange={(e) => setFactor(Number(e.target.value))}>
            <option value="1.2">1.2 · 거의 앉아서</option>
            <option value="1.3">1.3 · 가벼움</option>
            <option value="1.4">1.4 · 보통</option>
            <option value="1.5">1.5 · 활동적</option>
          </select>
        </label>
        <p className="hint">생활 활동 열량을 직접 입력하지 않은 날에만 적용해요.</p>
        {error && <p role="alert">{error}</p>}
        <Button type="submit" disabled={busy}>
          <Calculator />
          체성분·목표 저장
        </Button>
      </form>
    </Sheet>
  );
}

const fields = [
  ['steps', '걸음 수', '보', 2147483647, true],
  ['life', '생활 활동', 'kcal', 1000000, false],
  ['exercise', '운동 소모량', 'kcal', 1000000, false],
  ['fastingWeight', '공복 체중', 'kg', 1000, false],
  ['sleep', '수면 시간', '분', 1440, true],
  ['water', '물', 'ml', 100000, true],
  ['caffeine', '카페인', 'mg', 100000, false],
  ['alcohol', '순알코올', 'g', 10000, false],
  ['fatigue', '운동 전 피로', '/ 10', 10, true],
  ['soreness', '근육통', '/ 10', 10, true],
] as const;
export function ActivitySheet({ data, close }: { data: DiaryData; close: () => void }) {
  const [day] = useState(data.day);
  const [raw, set] = useState<Record<string, string>>(() =>
    Object.fromEntries(fields.map(([id]) => [id, str(day.activity[id])])),
  );
  const [busy, saving] = useState(false);
  const [error, report] = useState('');
  async function submit() {
    if (busy) return;
    const activity: Activity = {};
    for (const [key, title, , max, integer] of fields) {
      const value = amount(raw[key]);
      if (value === undefined) continue;
      if (
        !inRange(value, 0, max) ||
        (key === 'fastingWeight' && value === 0) ||
        (integer && !Number.isInteger(value))
      )
        return report(
          title +
            ' 값을 확인해 주세요. 최대 ' +
            fmt(max) +
            '까지 ' +
            (integer ? '정수로 ' : '') +
            '입력해요.',
        );
      activity[key] = value;
    }
    saving(true);
    try {
      await saveDay({ ...day, activity });
      close();
    } catch (e) {
      report(explain(e));
      saving(false);
    }
  }
  return (
    <Sheet title="하루 활동 기록" close={close}>
      <form
        className="diary-form"
        onSubmit={(e) => {
          e.preventDefault();
          void submit();
        }}
      >
        <h3>{day.date}</h3>
        <p className="hint">
          걸음은 따로 집계해요. 생활 활동에는 운동을 제외한 열량을 입력하세요. 운동 소모량을 입력하면
          세트 추정치 대신 사용해요.
        </p>
        <div className="field-pair">
          {fields.map(([id, title, unit, , integer]) => (
            <Field
              key={id}
              label={title}
              unit={unit}
              integer={integer}
              value={raw[id]}
              change={(v) => set({ ...raw, [id]: v })}
            />
          ))}
        </div>
        <p className="hint">
          모르면 비워 두세요. 수면은 일어난 날에 기록하고, 피로와 근육통은 0(없음)부터 10까지 입력해요.
        </p>
        {error && <p role="alert">{error}</p>}
        <Button type="submit" disabled={busy}>
          <Check />
          활동 저장
        </Button>
      </form>
    </Sheet>
  );
}
