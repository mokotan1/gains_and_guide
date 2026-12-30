import { useEffect, useRef, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { ArrowLeft, Barcode, Camera, Check, ChevronLeft, ChevronRight, Search, Star } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { type DiaryData, explain, favorite, product, saveEntry } from '@/lib/diary';
import { captureAutoSend } from '@/lib/auto-send';
import { type ProductHint, ProductIssue, remoteProduct, searchFood, similarFoods, matchSaved } from '@/lib/food-catalog';
import {
  type Entry,
  type Food,
  type Meal,
  type Nutrient,
  type Nutrients,
  amount,
  checkLabel,
  fmt,
  inRange,
  kcal,
  macroEnergy,
  macros,
  mealIds,
  meals,
  nutrientIds,
  nutrientInfo,
  validBarcode,
  validFood,
  validPortion,
} from '@/lib/nutrition';
import { Field, Sheet } from './forms';

const groups = ['전체', '자연식품', '배달 음식', '완제품'];
const stores = ['전체', 'CU', 'GS25', '세븐일레븐', '이마트24'];
const mask = (n: number) => (n === 0 ? 0 : 1 << (n - 1));
const tabs = ['검색', '즐겨찾기', '직접 입력', '탄단지', '바코드'] as const;
type Tab = (typeof tabs)[number];
function newFood(code?: string): Food {
  return {
    id: code ? 'barcode:' + code.padStart(14, '0') : crypto.randomUUID(),
    name: '',
    custom: true,
    unit: '회',
    basis: 1,
    kcal: NaN,
    barcode: code,
    source: '직접 입력',
    nutrients: {},
  };
}
function FoodRows({ foods, pick, data }: { foods: Food[]; pick: (f: Food) => void; data: DiaryData }) {
  const [error, report] = useState('');
  return (
    <div className="food-results">
      {foods.map((f) => {
        const marked = data.favorites.some((it) => it.id === f.id);
        return (
          <div key={f.id} className="food-result">
            <button type="button" className="food-pick" onClick={() => pick(f)}>
              <strong>{f.name}</strong>
              <small>
                {f.manufacturer && f.manufacturer !== '해당없음' ? f.manufacturer + ' · ' : ''}
                {fmt(f.basis)}
                {f.unit}당 {fmt(f.kcal)} kcal
                {f.portion ? ' · 1회 ' + fmt(f.portion) + f.unit : ''}
              </small>
              {macros.some((id) => f.nutrients[id] !== undefined) && (
                <small>
                  {macros
                    .map(
                      (id) =>
                        nutrientInfo[id][0] +
                        ' ' +
                        (f.nutrients[id] === undefined ? '—' : fmt(f.nutrients[id]) + 'g'),
                    )
                    .join(' · ')}
                </small>
              )}
            </button>
            <button
              className="star"
              aria-pressed={marked}
              aria-label={f.name + ' 즐겨찾기'}
              onClick={() => {
                void favorite(f, !marked).catch((e) => report(explain(e)));
              }}
            >
              <Star size={19} fill={marked ? 'currentColor' : 'none'} />
            </button>
          </div>
        );
      })}
      {error && <p role="alert">{error}</p>}
    </div>
  );
}

function MacroLookup({
  data,
  pick,
  manual,
}: {
  data: DiaryData;
  pick: (f: Food) => void;
  manual: (n: Nutrients) => void;
}) {
  const [grams, set] = useState({ c: '', p: '', f: '' });
  const [query, run] = useState<Nutrients>();
  const nutrients = { c: amount(grams.c), p: amount(grams.p), f: amount(grams.f) };
  const valid = macros.every((id) => inRange(nutrients[id], 0, 1e5)) && !!macroEnergy(nutrients);
  const matches = useQuery({
    queryKey: ['similar-foods', query],
    queryFn: () => similarFoods(query!),
    enabled: !!query,
    retry: false,
  });
  return (
    <div className="diary-form">
      <p className="hint">영양표에 적힌 탄단지를 입력하면 열량 비율이 비슷한 식품을 찾아요.</p>
      <div className="macro-fields">
        {macros.map((id) => (
          <Field
            key={id}
            label={nutrientInfo[id][0]}
            unit="g"
            value={grams[id]}
            change={(v) => {
              set({ ...grams, [id]: v });
              run(undefined);
            }}
            required
          />
        ))}
      </div>
      {valid && <p className="hint" role="status">탄단지 환산 열량 {fmt(macroEnergy(nutrients)!, 1)} kcal</p>}
      <Button disabled={!valid} onClick={() => run(nutrients)}>
        <Search />
        유사 식품 찾기
      </Button>
      <Button variant="outline" disabled={!valid} onClick={() => manual(nutrients)}>
        입력한 성분으로 직접 기록
      </Button>
      {query &&
        (matches.isPending ? (
          <p>식품을 비교하고 있어요…</p>
        ) : matches.isError ? (
          <p role="alert">식품 목록을 불러오지 못했어요.</p>
        ) : !matches.data.length ? (
          <p>유사한 식품이 없어요.</p>
        ) : (
          <FoodRows data={data} pick={pick} foods={matches.data} />
        ))}
    </div>
  );
}

function BarcodeLookup({ pick }: { pick: (food: Food) => void }) {
  const active = useRef(false);
  useEffect(() => {
    active.current = true;
    return () => {
      active.current = false;
    };
  }, []);
  const [raw, set] = useState('');
  const code = raw.replace(/[\s-]/g, '');
  const [method, setMethod] = useState<'scan' | 'manual'>('manual');
  const fileInput = useRef<HTMLInputElement>(null);
  const [reading, setReading] = useState(false);
  const [message, report] = useState('');
  const [hint, setHint] = useState<ProductHint>();
  const [choices, setChoices] = useState<ProductHint[]>([]);
  const [cached, setCached] = useState<Food>();
  const ref = hint?.reference;
  const [busy, waiting] = useState(false);
  function changeCode(value: string, route: 'manual' | 'scan' = 'manual') {
    set(value);
    setMethod(route);
    setHint(undefined);
    setChoices([]);
    setCached(undefined);
    report('');
  }
  async function readPhoto(file: File) {
    changeCode('');
    if (file.size > 25 * 1024 * 1024) return report('25MB 이하의 사진을 선택해 주세요.');
    setReading(true);
    try {
      const { readBarcodePhoto } = await import('@/lib/barcode-photo');
      if (!active.current) return;
      const scanned = await readBarcodePhoto(file);
      if (!active.current) return;
      if (!scanned) return report('바코드 전체가 선명하게 나오도록 다시 찍거나 번호를 입력하세요.');
      changeCode(scanned, 'scan');
      report('사진에서 번호를 읽었어요. 포장과 같은지 확인하고 조회하세요.');
    } catch {
      if (active.current) report('사진을 읽지 못했어요. 다른 사진을 선택하거나 번호를 입력하세요.');
    } finally {
      if (active.current) setReading(false);
    }
  }
  async function lookup(refresh = false) {
    if (busy || reading) return;
    setHint(undefined);
    setChoices([]);
    if (!validBarcode(code)) return report('바코드 숫자와 마지막 검증 숫자를 확인해 주세요.');
    waiting(true);
    report('');
    try {
      if (!refresh) {
        const saved = await product(code);
        if (!active.current) return;
        if (saved) {
          setCached(saved);
          return;
        }
      }
      const food = await remoteProduct(code, method);
      if (!active.current) return;
      if (food) pick(food);
      else report(cached ? '온라인에서 찾지 못했어요. 기기에 저장한 제품은 그대로 사용할 수 있어요.'
        : '등록된 제품이 없어요. 영양표를 직접 입력할 수 있어요.');
    } catch (error) {
      if (!active.current) return;
      if (error instanceof ProductIssue) {
        setHint(error.hint);
        setChoices(error.candidates);
      }
      report(
        error instanceof ProductIssue
          ? error.message
          : '제품 조회에 실패했어요. 다시 시도하거나 직접 입력하세요.',
      );
    } finally {
      waiting(false);
    }
  }
  return (
    <div className="diary-form">
      <p className="hint">
        사진은 이 기기에서만 읽어요. 온라인 조회 시 번호와 입력 방식만 보내고, 미등록이면 별도로 집계해요.
      </p>
      <input type="file" hidden ref={fileInput} accept="image/*" aria-label="바코드 사진 선택"
        disabled={busy || reading} onChange={(e) => {
          const file = e.target.files?.[0];
          e.target.value = '';
          if (file) void readPhoto(file);
        }} />
      <Button variant="outline" disabled={busy || reading} onClick={() => fileInput.current?.click()}>
        <Camera />{reading ? '사진 읽는 중…' : '바코드 사진으로 찾기'}
      </Button>
      <label className="diary-field">
        바코드 번호
        <span>
          <input
            inputMode="numeric"
            value={raw}
            disabled={busy || reading}
            placeholder="8자리 또는 12~14자리"
            onChange={(e) => changeCode(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter') void lookup(!!cached);
            }}
          />
        </span>
      </label>
      {cached && (
        <div className="grid min-w-0 gap-2 rounded-xl border p-3 [overflow-wrap:anywhere]">
          <strong>{cached.name}</strong>
          <small>{[cached.manufacturer, '기기에 저장한 제품'].filter(Boolean).join(' · ')}</small>
          <small>{cached.basis}{cached.unit}당 {cached.kcal} kcal</small>
          <Button disabled={busy} onClick={() => pick(cached)}>저장한 제품 사용</Button>
        </div>
      )}
      <Button disabled={busy || reading} onClick={() => lookup(!!cached)}>
        <Barcode />
        {busy ? '조회 중…' : cached ? '온라인으로 다시 조회' : '바코드로 찾기'}
      </Button>
      {message && <p role="status">{message}</p>}
      {!hint && choices.map((choice, index) => (
        <button
          type="button"
          className="grid min-w-0 gap-1 rounded-xl border border-[#cfdfd9] p-3 text-left [overflow-wrap:anywhere] hover:border-[#106354] hover:bg-[#edf7f3] focus-visible:outline-2 focus-visible:outline-[#106354]"
          key={index}
          onClick={() => {
            setHint(choice);
            report('선택한 제품의 기준량과 영양표를 포장과 비교해 주세요.');
          }}
        >
          <strong>{choice.name}</strong>
          <small>{choice.manufacturer}</small>
          {choice.reference && <small>{choice.reference.basis}{choice.reference.unit}당 {choice.reference.kcal} kcal</small>}
        </button>
      ))}
      {hint && (
        <div className="grid min-w-0 gap-2 rounded-xl border p-3 [overflow-wrap:anywhere]">
          <strong>{hint.name}</strong>
          <small>{[hint.manufacturer, hint.category, '식약처 C005'].filter(Boolean).join(' · ')}</small>
          {choices.length > 0 && (
            <Button variant="outline" onClick={() => {
              setHint(undefined);
              report('포장과 일치하는 제품과 제조사를 선택해 주세요.');
            }}>다른 후보 보기</Button>
          )}
          {hint.retired && <small>생산 종료 또는 폐업 기록이 있는 제품이에요.</small>}
          {ref ? (
            <>
              <small>
                식약처 {ref.year}년 자료 · {ref.match === 'name' ? '제품명과 제조사만 일치' : '품목보고번호 일치'}
              </small>
              <p>{ref.basis}{ref.unit}당 {ref.kcal} kcal</p>
              <small>탄수화물 {ref.nutrients.c}g · 단백질 {ref.nutrients.p}g · 지방 {ref.nutrients.f}g</small>
              <Button onClick={() => pick({
                ...newFood(code), name: hint.name, manufacturer: hint.manufacturer, basis: ref.basis, unit: ref.unit,
                kcal: ref.kcal, nutrients: ref.nutrients, source: '포장 확인 · 식약처 ' + ref.year,
              })}>
                영양표와 일치해요 · 검토하기
              </Button>
            </>
          ) : (
            <Button onClick={() => pick({ ...newFood(code), name: hint.name, manufacturer: hint.manufacturer })}>
              이 제품명으로 직접 입력
            </Button>
          )}
        </div>
      )}
      {validBarcode(code) && (
        <Button variant="outline" disabled={busy} onClick={() => pick(newFood(code))}>
          {hint || choices.length > 0 ? '빈 양식으로 직접 입력' : '이 번호에 영양표 직접 등록'}
        </Button>
      )}
    </div>
  );
}

function FavoriteFoods({ data, pick }: { data: DiaryData; pick: (f: Food) => void }) {
  const [filter, setFilter] = useState('');
  const matches = matchSaved(data.favorites, filter);
  if (!data.favorites.length) return <p className="hint">검색 결과나 최근 기록에서 별을 눌러 저장하세요.</p>;
  return (
    <>
      <label className="food-search">
        <Search size={20} />
        <input type="search" aria-label="즐겨찾기 검색" placeholder="즐겨찾기 검색"
          value={filter} onChange={(e) => setFilter(e.target.value)} />
      </label>
      {matches.length ? <FoodRows data={data} pick={pick} foods={matches} /> :
        <p className="hint">검색어와 일치하는 즐겨찾기가 없어요.</p>}
    </>
  );
}

function SearchFoods({ data, pick }: { data: DiaryData; pick: (f: Food) => void }) {
  const [raw, type] = useState(''),
    [query, setQuery] = useState('');
  const [group, filter] = useState(0),
    [store, select] = useState(0),
    [page, go] = useState(0);
  const [localOnly, setLocalOnly] = useState(false);
  useEffect(() => {
    const t = setTimeout(() => setQuery(raw.trim()), 300);
    return () => clearTimeout(t);
  }, [raw]);
  const active = !!query || !!group;
  const ready = query === raw.trim();
  const saved = ready && query && !group && !page
    ? matchSaved([...data.recent, ...data.favorites], query)
        .filter((food) => food.barcode || food.custom)
    : [];
  const results = useQuery({
    queryKey: ['foods', query, group, store, page, localOnly],
    enabled: active && ready,
    queryFn: ({ signal }) => searchFood(query, mask(group), mask(store), page, signal, localOnly),
    retry: false,
    staleTime: 60000,
  });
  function reset() {
    go(0);
    setLocalOnly(false);
  }
  return (
    <div className="diary-form">
      <label className="food-search">
        <Search size={20} />
        <input
          autoFocus
          type="search"
          aria-label="식품 이름 검색"
          placeholder="식품 이름 검색"
          maxLength={80}
          value={raw}
          onChange={(e) => {
            type(e.target.value);
            reset();
          }}
        />
      </label>
      <div className="option-row">
        {groups.map((g, i) => (
          <button
            key={g}
            aria-pressed={group === i}
            onClick={() => {
              filter(i);
              select(0);
              reset();
            }}
          >
            {g}
          </button>
        ))}
      </div>
      {group === 3 && (
        <div className="option-row">
          {stores.map((s, i) => (
            <button
              key={s}
              aria-pressed={store === i}
              onClick={() => {
                select(i);
                reset();
              }}
            >
              {s}
            </button>
          ))}
        </div>
      )}
      {saved.length > 0 && (
        <>
          <h3>내가 기록한 식품</h3>
          <FoodRows data={data} foods={saved} pick={pick} />
        </>
      )}
      {!ready ? (
        <p className="hint">검색 중…</p>
      ) : !active ? (
        <>
          <h3>최근 기록</h3>
          {data.recent.length ? (
            <FoodRows data={data} pick={pick} foods={data.recent.slice(0, 20)} />
          ) : (
            <p className="hint">음식을 검색하거나 직접 입력해 첫 식사를 기록하세요.</p>
          )}
        </>
      ) : results.isPending ? (
        <p role="status">검색 중…</p>
      ) : results.isError ? (
        <>
          <p role="alert">식품을 불러오지 못했어요. 직접 입력도 가능해요.</p>
          <Button variant="outline" onClick={() => results.refetch()}>
            다시 시도
          </Button>
        </>
      ) : (
        <>
          <p className="hint">
            {results.data.local ? '기본 식품 목록' : '식약처 식품영양성분DB'} ·{' '}
            {results.data.total != null ? fmt(results.data.total) + '건' : page + 1 + '쪽'}
          </p>
          {!results.data.items.length ? (
            <p>{saved.length ? '기본 목록에 추가 결과가 없어요.' : '일치하는 식품이 없어요.'}</p>
          ) : (
            <FoodRows data={data} pick={pick} foods={results.data.items} />
          )}
          {(page > 0 || results.data.more) && (
            <div className="option-row">
              <button disabled={!page} onClick={() => go(page - 1)}>
                <ChevronLeft />
                이전
              </button>
              <button
                disabled={!results.data.more}
                onClick={() => {
                  setLocalOnly(results.data.local);
                  go(page + 1);
                }}
              >
                다음
                <ChevronRight />
              </button>
            </div>
          )}
        </>
      )}
    </div>
  );
}

const mainInputs: Nutrient[] = ['c', 'p', 'f', 'na'];
// A product can be re-labelled or a barcode reused. Don't turn one serving into one gram.
function samePortion(a: Food, b: Food) {
  return a.id === b.id && a.unit === b.unit && (!(a.barcode || b.barcode) ||
    (a.name === b.name && a.manufacturer === b.manufacturer &&
      a.basis === b.basis && a.kcal === b.kcal));
}

function EntryEditor({
  food,
  entry,
  meal,
  date,
  back,
  done,
}: {
  food: Food;
  entry?: Entry;
  meal: Meal;
  date: string;
  back: () => void;
  done: (again: boolean) => void;
}) {
  const [manual, setManual] = useState(!!food.custom);
  const [name, setName] = useState(food.name);
  const [unit, setUnit] = useState(food.unit);
  const [basis, setBasis] = useState(String(food.basis));
  const [energy, setEnergy] = useState(Number.isFinite(food.kcal) ? String(food.kcal) : '');
  const [grams, setGrams] = useState<Record<string, string>>(() =>
    Object.fromEntries(nutrientIds.map((id) => [id, String(food.nutrients[id] ?? '')])),
  );
  const [portion, setPortion] = useState(String(food.portion ?? ''));
  const [qty, setQty] = useState(
    String(entry && samePortion(entry.food, food) ? entry.quantity : (food.portion ?? food.basis)),
  );
  const [count, setCount] = useState<string>();
  const [error, report] = useState('');
  const [busy, saving] = useState(false);
  const nutrients = manual
    ? Object.fromEntries(
        nutrientIds.filter((id) => grams[id].trim()).map((id) => [id, amount(grams[id])]),
      )
    : food.nutrients;
  const ref: Food = {
    ...food,
    name: name.trim(),
    manufacturer: name.trim() === food.name ? food.manufacturer : undefined,
    unit,
    basis: amount(basis) ?? 0,
    kcal: amount(energy) ?? NaN,
    nutrients,
    portion: amount(portion),
  };
  const serving = ref.portion;
  const quantity = amount(qty) ?? 0;
  const valid = validPortion(ref, quantity);
  const derived = macroEnergy(nutrients);
  const calculated = derived === undefined ? undefined : Number(derived.toFixed(6));
  function nutrientField(id: Nutrient) {
    return (
      <Field
        key={id}
        label={nutrientInfo[id][0]}
        unit={nutrientInfo[id][1]}
        value={grams[id]}
        change={(v) => setGrams({ ...grams, [id]: v })}
      />
    );
  }
  async function submit(again: boolean) {
    if (!validFood(ref, quantity))
      return report(
        '음식 이름, 기준량과 먹은 양, 열량을 확인하세요. 영양성분은 0 이상으로 입력해 주세요.',
      );
    if (busy) return;
    saving(true);
    try {
      const savedFood =
        manual && !food.custom
          ? {
              ...newFood(food.barcode),
              name: ref.name,
              unit,
              basis: ref.basis,
              kcal: ref.kcal,
              nutrients,
              portion: ref.portion,
              source: '영양표 직접 입력',
            }
          : ref;
      const send = captureAutoSend();
      const id = entry?.id ?? crypto.randomUUID();
      await saveEntry({
        id,
        version: entry?.version ?? 0,
        date,
        meal,
        food: savedFood,
        quantity,
      });
      if (!entry) send({ kind: 'food', id, date, version: 1, data: { meal, food: savedFood, quantity } });
      done(again);
    } catch (e) {
      report(explain(e));
      saving(false);
    }
  }
  return (
    <form
      className="diary-form"
      onSubmit={(e) => {
        e.preventDefault();
        void submit(false);
      }}
    >
      <button type="button" onClick={back} className="link-button">
        <ArrowLeft size={16} />
        식품 다시 선택
      </button>
      {manual ? (
        <>
          <label className="diary-field">
            음식 이름
            <span>
              <input
                required
                maxLength={200}
                placeholder="음식이나 제품 이름"
                value={name}
                onChange={(e) => setName(e.target.value)}
              />
            </span>
          </label>
          <div className="field-pair">
            <label className="diary-field">
              단위
              <select
                value={unit}
                onChange={(e) => {
                  const u = e.target.value as Food['unit'];
                  setUnit(u);
                  const b = u === '회' ? '1' : '100';
                  setBasis(b);
                  setQty(b);
                  setPortion('');
                  setCount(undefined);
                }}
              >
                {['회', 'g', 'ml'].map((u) => (
                  <option key={u}>{u}</option>
                ))}
              </select>
            </label>
            <Field
              label="기준량"
              value={basis}
              unit={unit}
              change={(v) => {
                if (qty === basis) setQty(v);
                setBasis(v);
              }}
              required
            />
          </div>
          <Field label="기준량당 열량" value={energy} unit="kcal" change={setEnergy} required />
          <div className="field-pair">{mainInputs.map(nutrientField)}</div>
          {calculated !== undefined && inRange(calculated, 0, 1e7) && calculated !== ref.kcal && (
            <Button variant="outline" onClick={() => setEnergy(String(calculated))}>
              탄단지 환산 열량 {fmt(calculated, 2)} kcal 적용
            </Button>
          )}
          <details>
            <summary>추가 영양성분</summary>
            <div className="field-pair mt-3">
              {nutrientIds.filter((id) => !mainInputs.includes(id)).map(nutrientField)}
            </div>
          </details>
          {valid && checkLabel(ref) && (
            <p className="label-note" role="status">
              탄단지 환산 열량은 {fmt(macroEnergy(nutrients)!, 0)} kcal예요. 입력한 열량과 차이가 커서
              기준량을 확인해 주세요.
            </p>
          )}
        </>
      ) : (
        <div className="food-reference">
          <h3>{food.name}</h3>
          <p>
            {fmt(food.basis)}
            {unit}당 <b>{fmt(food.kcal)} kcal</b>
          </p>
          <p className="hint">
            {[food.source, food.manufacturer, food.sourceDate].filter(Boolean).join(' · ')}
          </p>
            {food.barcode && (
              <p className="hint">바코드 {food.barcode} · 포장의 제품명과 영양표를 확인하세요.</p>
            )}
          <details>
            <summary>기준량당 영양성분</summary>
            {nutrientIds.map((id) => {
              const v = food.nutrients[id] ?? food.nutrients._e?.[id]?.[0];
              return v === undefined ? null : (
                <div key={id} className="nutrient-row">
                  <span>{nutrientInfo[id][0]}</span>
                  <b>
                    {food.nutrients[id] === undefined ? '약 ' : ''}
                    {fmt(v, 2)} {nutrientInfo[id][1]}
                  </b>
                </div>
              );
            })}
          </details>
          <Button variant="outline" className="mt-3" onClick={() => setManual(true)}>
            제품 영양표시로 직접 입력
          </Button>
        </div>
      )}
      <hr />
      <Field
        label="먹은 양"
        value={qty}
        unit={unit}
        change={(v) => {
          setCount(undefined);
          setQty(v);
        }}
        required
      />
      {unit !== '회' && (
        <div className="field-pair">
          <Field
            label="내 1회량"
            value={portion}
            unit={unit}
            change={(v) => {
              setCount(undefined);
              setPortion(v);
              if (v) setQty(v);
            }}
          />
          {serving && Number.isFinite(serving) ? (
            <Field
              label="먹은 횟수"
              unit="회"
              value={count ?? (quantity > 0 ? String(Number((quantity / serving).toFixed(6))) : '')}
              change={(v) => {
                setCount(v);
                const n = amount(v);
                setQty(n ? String(Number((serving * n).toFixed(6))) : '');
              }}
            />
          ) : null}
        </div>
      )}
      {ref.portion || unit === '회' ? (
        <div className="option-row">
          {[0.5, 1, 1.5, 2].map((n) => {
            const q = Number(((ref.portion ?? 1) * n).toFixed(6));
            return (
              <button
                type="button"
                key={n}
                aria-pressed={q === quantity}
                onClick={() => {
                  setCount(undefined);
                  setQty(String(q));
                }}
              >
                {n}회
              </button>
            );
          })}
        </div>
      ) : (
        <p className="hint">기준량과 실제 먹은 양을 구분해 주세요.</p>
      )}
      {valid && (
        <div className="portion-preview">
          <strong>섭취 열량 {fmt(kcal({ food: ref, quantity }), 0)} kcal</strong>
          <small>
            {macros
              .map((id) => {
                const n = ref.nutrients[id] ?? ref.nutrients._e?.[id]?.[0];
                return (
                  nutrientInfo[id][0] +
                  ' ' +
                  (n === undefined
                    ? '—'
                    : (ref.nutrients[id] === undefined ? '약 ' : '') + fmt(n * quantity / ref.basis) + 'g')
                );
              })
              .join(' · ')}
          </small>
        </div>
      )}
      {error && <p role="alert">{error}</p>}
      <div className="form-actions">
        {!entry && (
          <Button variant="outline" disabled={busy} onClick={() => submit(true)}>
            저장하고 계속 추가
          </Button>
        )}
        <Button type="submit" disabled={busy}>
          <Check />
          {entry ? '수정 저장' : '식사 저장'}
        </Button>
      </div>
    </form>
  );
}

export function FoodSheet({
  data,
  initial,
  close,
}: {
  data: DiaryData;
  initial: { meal: Meal; entry?: Entry };
  close: () => void;
}) {
  const [meal, setMeal] = useState(initial.meal);
  const [tab, setTab] = useState<Tab>('검색');
  const [selected, setFood] = useState(initial.entry?.food);
  const [saved, setSaved] = useState(false);
  function pick(food: Food) {
    const remembered = data.recent.find((x) => samePortion(x, food));
    setFood(remembered?.portion ? { ...food, portion: remembered.portion } : food);
    setSaved(false);
  }
  return (
    <Sheet title={initial.entry ? '식사 수정' : '식사 추가'} close={close}>
      <div className="diary-form">
        <div className="option-row meal-options">
          {mealIds.map((id) => (
            <button key={id} aria-pressed={meal === id} onClick={() => setMeal(id)}>
              {meals[id]}
            </button>
          ))}
        </div>
        {selected ? (
          <EntryEditor
            food={selected}
            entry={initial.entry}
            meal={meal}
            date={data.date}
            back={() => {
              setFood(undefined);
              setTab('검색');
            }}
            done={(again) => {
              if (!again) return close();
              setFood(undefined);
              setTab('검색');
              setSaved(true);
            }}
          />
        ) : (
          <>
            {saved && (
              <p className="hint" role="status">
                저장했어요. 다음 음식을 선택하세요.
              </p>
            )}
            <div className="food-tabs">
              {tabs.map((t) => (
                <button
                  key={t}
                  aria-pressed={tab === t}
                  onClick={() => {
                    if (t === '직접 입력') pick(newFood());
                    else setTab(t);
                  }}
                >
                  {t}
                </button>
              ))}
            </div>
            {tab === '검색' && <SearchFoods data={data} pick={pick} />}
            {tab === '즐겨찾기' && <FavoriteFoods data={data} pick={pick} />}
            {tab === '탄단지' && (
              <MacroLookup
                data={data}
                pick={pick}
                manual={(n) =>
                  pick({
                    ...newFood(),
                    kcal: Number(macroEnergy(n)!.toFixed(3)),
                    nutrients: n,
                    source: '탄단지 환산',
                  })
                }
              />
            )}
            {tab === '바코드' && <BarcodeLookup pick={pick} />}
          </>
        )}
      </div>
    </Sheet>
  );
}
