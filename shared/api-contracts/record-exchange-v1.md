# 운동·식사·섭취 목표 교환 v1

[마이그레이션](../../infra/records/supabase/migrations/20261223100000_record_exchange.sql)은 기존 일별 지표 마이그레이션 없이도 적용할 수 있다. 개인 데이터를 저장하는 `records` 스키마는 Data API에 노출하지 않는다. HTTP 진입점은 `api` 스키마의 함수 두 개 또는 이를 호출하는 동일 이름의 공개 스키마 래퍼다. 래퍼도 호출자 권한으로 실행하고 비로그인 실행 권한을 회수한다.

두 RPC 모두 `POST /rest/v1/rpc/<함수명>`에 JSON을 전송한다. 개인 기록 프로젝트의 공개용 `apikey`와 해당 프로젝트에 로그인한 사용자의 `Authorization: Bearer <access_token>`을 사용한다. `api`를 직접 노출하는 경우 `Content-Profile: api`를 추가한다. 소유자는 항상 서버의 `auth.uid()`로 결정한다. 식품 조회 요청에는 사용자 인증 토큰을 보내지 않는다.

## 날짜별 읽기

`read_records_v1` 요청 예시

```json
{"p_input":{"date":"2027-01-12"}}
```

응답은 해당 날짜의 운동·식사와 날짜에 관계없이 동일한 전역 섭취 목표를 포함한다. 없으면 빈 배열을 반환한다. 날짜는 사용자가 기록한 현지 달력 기준이다. 기기가 이동하더라도 UTC 시각에서 날짜를 다시 만들지 않는다.

```json
{
  "records": [
    {
      "kind": "food",
      "id": "49b80c64-d41c-4cff-a93c-f99369b40ca6",
      "date": "2027-01-12",
      "version": 1,
      "data": {
        "meal": "lunch",
        "quantity": 150,
        "food": {
          "id": "example", "name": "테스트 식품", "unit": "g",
          "basis": 100, "kcal": 125, "nutrients": {"p": 2, "na": 0}, "source": "직접 입력"
        }
      }
    },
    {
      "kind": "goal", "id": "goal", "date": "1970-01-01", "version": 1,
      "data": {"mode":"expenditureMinusDeficit","factor":1.3,"deficit":300}
    }
  ]
}
```

## 단건 저장

`save_record_v1`은 한 번에 하나의 기록 전체를 저장한다. 운동은 세트 배열까지 한 트랜잭션으로 저장한다.

```json
{
  "p_input": {
    "request_id": "25e4446e-8ac0-438f-95a3-e91dd8fe9280",
    "expected_version": 0,
    "kind": "workout",
    "id": "7d4ca688-ebf0-4780-bcae-d8f73d910a74",
    "date": "2027-01-12",
    "data": {
      "started_at": "2027-01-11T15:00:00.000Z",
      "sets": [
        {"id":"f50b8699-075e-48e0-b61e-921be9170930","exercise_id":"Barbell Squat","name":"백 스쿼트","kg":62.5,"reps":8}
      ]
    }
  }
}
```

성공 예시는 `{"version":1}`이다.

- 서버 키는 사용자, `kind`, `id` 조합이다. `id`는 공백뿐인 값을 제외한 1~128자 문자열이다. 기존 앱 ID를 유지하고 새 기록과 세트에는 UUID를 권장한다. 기록의 `date`를 바꿔 저장할 수 없다.
- 새 기록은 `expected_version=0`, 수정은 마지막으로 확인한 서버 버전을 보낸다. 성공 시 1이 증가한다. 로컬 편집 횟수를 서버 버전으로 쓰지 않는다.
- `request_id`는 변경을 시작할 때 생성하는 UUID다. 응답을 잃었을 때 **같은 요청 전체**를 다시 보내면 최초의 저장 버전이 반환된다. 이후 버전이 있을 수 있으므로 최신 상태는 다시 읽는다. 실패한 변경은 영수증을 남기지 않는다.
- 다른 입력에 같은 요청 ID를 쓰면 `request_conflict`, 버전 또는 날짜가 맞지 않으면 `version_conflict`다. 둘 다 HTTP 409다. 다시 읽고 사용자의 선택을 받은 다음 새 요청 ID를 사용한다. 원격에서 보이지 않는 로컬 기록을 삭제하지 않는다. v1은 삭제를 전파하지 않는다.
- JSONB 문자열 표현 기준 요청 본문 `p_input`은 256 KiB 이내다. 지정하지 않은 키와 명시적 null은 거부한다. 선택값은 없으면 생략하고 0은 그대로 보존한다. 자격 증명, 사용자 ID, 체성분, GPS, 건강 앱 원문, 사진은 기록 데이터로 보내지 않는다.

## 데이터 형식

| 종류 | 허용 필드와 값 |
| --- | --- |
| `workout` | `started_at`은 초까지 포함한 UTC ISO 형식으로 끝은 Z, 소수 초 최대 6자리. `sets`는 순서대로 1~500개. 각 세트의 `id`는 세션 내 유일한 1~128자 문자열, `exercise_id`·`name`은 각 1~256자. `kg`는 0~9999.999, 소수 셋째 자리까지 허용하고 `reps`는 1~9999 정수. |
| `goal` | `id`는 항상 `goal`, `date`는 항상 `1970-01-01`. `mode`는 fixed, fixedPlusExercise, expenditureMinusDeficit 중 하나. `factor`는 1~1.6, `deficit`은 0~1000 kcal 정수. 선택값 `fixed`는 1~1,000,000 kcal 정수. |
| `food` | `meal`은 breakfast, lunch, dinner, snack 중 하나. `quantity`는 실제 섭취량. `food`는 저장 시점의 식품 정보. |

식품은 `id` 및 `source` 각 1~256자, `name` 1~200자, `unit` g·ml·회, `basis` 기준량, `kcal` 기준량당 열량 0~10,000,000, `nutrients` 기준량당 영양값이 필수다. `portion` 1회량, `manufacturer` 1~256자, `sourceDate` 1~64자, `barcode` 8자리 또는 12~14자리 숫자 문자열, `custom` 불리언은 선택이다. `quantity`, `basis`, `portion`은 모두 같은 단위의 0.000001~10,000,000 값이다. 환산한 열량은 2,147,483,647 kcal 이하여야 한다.

영양값은 [웹의 영양소 코드 및 단위](../../apps/web/src/lib/nutrition.ts)와 [앱의 영양소 직렬화](../../lib/features/nutrition/domain/food_nutrients.dart)를 사용한다. 미제공이면 빈 객체를 보낸다. 23개 코드별 값은 0~100,000,000이다. 선택 메타데이터 `_e`는 코드별 [중앙값, 하한, 상한, 표본 수, 출처, 신뢰도], `_r`은 코드 또는 kcal별 [하한 배수, 상한 배수], `_rs`는 범위 출처다. 출처는 1~256자, 신뢰도는 m 또는 l, 표본 수는 양의 정수다.

## 검증

기존 로컬 테스트와 동일하게 `build/records-test`에서 `@electric-sql/pglite`를 사용할 수 있을 때 저장소 루트에서 실행한다. 합성 계정 두 개만 사용하는 메모리 DB이며 운영 프로젝트에 연결하지 않는다.

```powershell
node infra/records/supabase/tests/exchange.mjs
node infra/records/supabase/tests/exchange.mjs --with-metrics
```
