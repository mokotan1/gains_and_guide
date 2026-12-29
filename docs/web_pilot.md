# Gains & Guide React 웹 제작 및 출시 계획

> 이 문서는 Vercel 기반 시범 운영 범위입니다. 이후 호스팅 변경은 [Cloudflare 이전 계획](cloudflare_migration.md)을 따릅니다.

2026-12-23 개정 · 기존 GitHub 레포 · Android 1.2.29+38 작업 트리 기준 · 1인 개발, 한국 시간

**현재 개인용 버전**  [React 웹 앱과 Flutter의 프로필](../apps/web/README.md)에서 이메일 로그인 후 완료한 근력 운동, 식사와 섭취 목표를 항목별로 옮길 수 있다. [개인 기록 프로젝트](../infra/records/README.md) `gains-and-guide`의 별도 `records` 스키마와 인증이 필요한 [REST 함수](../shared/api-contracts/record-exchange-v1.md)를 사용한다. 로컬 테스트는 별도 가상 계정과 임시 DB를 사용한다. 신체 측정값은 기기에서만 처리한다. 웹 자동 동기화를 켜면 앱이 기록을 전송하고 웹은 계정 사본을 자동 조회한다. 아래의 초대 전용 정책과 양방향 동기화는 계획에 해당한다.

**목표는 앱 설치 없이 휴대폰에서 운동을 끝내고, PC에서 같은 계정으로 그 기록을 다시 보는 것이다.** 테스터를 구하기 전까지 본인 계정으로 운영한다. 1월 12일 기기 간 저장을 먼저 검증하고, 1월 28일 비공개 출시를 목표로 한다. 저장·권한·복원 시험이 실패하면 출시를 미룬다.

## 1. 출시 범위와 기술 선택

| 영역 | 첫 버전의 선택 | 결정 근거 |
| --- | --- | --- |
| 화면 | React, Next.js App Router, TypeScript, Tailwind CSS, shadcn/ui | 모바일에서 한 손으로 쓸 수 있는 입력 폼과 PC용 2열 화면을 같은 컴포넌트로 구성한다. |
| 상태 관리 | TanStack Query, Zustand | 서버 조회와 갱신은 Query, 편집 중인 세트·선택 상태는 Zustand가 맡는다. |
| 브라우저 저장 | Dexie.js로 IndexedDB에 사용자별 진행 중 초안과 전송 대기 요청 보관 | 새로고침과 일시적 단절을 견딘다. 서버가 확인한 기록만 다른 기기에 표시한다. |
| 인증과 API 서버 | [서울 리전](https://supabase.com/docs/guides/platform/regions) 신규 Supabase Auth + PostgREST + PostgreSQL 함수(RPC) | 로그인, 사용자별 조회, 세션 전체 원자적 저장에 필요한 서버 기능을 제공한다. 상시 실행할 별도 API 프로세스를 줄인다. |
| 검색 | 기존 서울 식품 Supabase에 읽기 전용 요청 | 기존 카탈로그와 검색 인덱스를 재사용한다. 개인 일지와 계정은 분리한다. |
| 배포 | GitHub Actions → Vercel | Preview에서 스테이징을 시험하고, 운영 설정으로 만든 후보를 검증한 뒤 도메인을 연결한다. |
| 검증 | ESLint, TypeScript, Vitest, React Testing Library, Playwright, 로컬 Supabase, Flutter test | 입력부터 저장까지 자동화하고 실제 휴대폰과 Android 계산 결과로 대조한다. |

**첫 출시**에는 오늘 화면, 종목 검색, 근력 세트 기록·수정·삭제, 휴식 타이머, 날짜별 이력, 식품 검색·수동 식단 입력, 주간 운동·영양 요약, 내보내기를 넣는다. 한 손 입력을 우선하고 PC에서는 입력부와 오늘 요약을 나란히 둔다. 첫 접속과 로그인에는 인터넷이 필요하다.

**다음 단계**로 루틴 편집·자동 증량·디로드, 달력 가져오기, 야외 GPS, Health Connect, 카메라 인식, 푸시, 대회와 AI 코칭을 남긴다. 이 기능은 웹 메뉴에서 숨긴다. 기존 Android와 [Render 백엔드](../render.yaml)는 유지한다. 서버 비밀 키나 긴 연산이 필요한 코칭을 추가할 때만 별도 FastAPI 경로를 검토한다.

### 기존 앱과 웹의 경계

- [기존 Flutter 앱](../pubspec.yaml)의 [초기화](../lib/core/bootstrap/app_startup.dart)와 [저장소](../lib/core/providers/repository_providers.dart)는 기기 DB와 모바일 플러그인에 의존한다. Android 코드는 현재 경로에 두고 웹은 별도 의존성, 빌드, 버전과 배포 이력을 갖는다. 첫 단계에서 기존 경로를 `apps/mobile`로 옮기지 않는다.
- [기기 DB](../lib/core/database/database_helper.dart)의 원본은 SQLite v31이다. [기존 동기화](workout_remote_sync.md)는 로컬 원본을 올리는 구조다. [로컬 사용자](../lib/core/auth/auth_session.dart)의 `local_…`와 웹 Auth UID를 자동 연결하지 않는다. [서울 식품 서버 운영 원칙](launch_database.md)에 따라 기존 프로젝트에 개인 테이블이나 전체 마이그레이션을 적용하지 않는다.
- [식품 검색 구현](../lib/features/nutrition/data/mfds_remote.dart)을 기준으로 TypeScript에서 `nutrients_z`를 Base64 디코딩한 뒤 zlib 압축을 푼다. 크기 제한을 둔 스트리밍 디코더와 런타임 스키마 검증을 사용한다. 공통 표본으로 한글·단위·영양값을 대조한다.

### 단일 저장소의 디렉터리와 소유 범위

```text
lib/ android/ test/          기존 Flutter 앱, SQLite 구현, Android 테스트
backend_ai/ render.yaml      기존 FastAPI와 Render 설정
assets/data/exercises.json   운동 카탈로그 원본 유지
apps/web/                    package.json, pnpm-lock.yaml, Next.js 설정
  src/app/                   로그인, 오늘, 운동, 식단, 리포트, 설정
  src/features/              기능별 React 컴포넌트, 훅, TypeScript 계산식
  src/lib/                   인증, API 클라이언트, Dexie, 전송 큐
  e2e/                       Playwright 시나리오와 합성 계정
shared/api-contracts/        버전별 JSON Schema, RPC 요청·응답과 오류 예시
shared/fixtures/             Dart와 TypeScript가 함께 읽는 입력과 기대 결과
infra/records/supabase/      개인 기록 DB 전용 config.toml, migrations/, tests/
supabase/                    기존 경로 유지, 개인 기록 배포 작업에서 제외
scripts/                     계약 검증, 공개 카탈로그 변환, 배포 대상 확인
.github/workflows/           변경 경로 판별, 웹 CI·스테이징·승격, DB·모바일 검사
```

**공통 계약.** RPC와 내보내기 형식의 원본은 JSON Schema로 관리한다. TypeScript는 빌드 시 입력·응답 타입을 생성하고 실행 중에는 스키마로 검증한다. 실제 DB 타입 생성 결과도 CI에서 비교한다. Android는 Dart 모델과 변환기를 유지한다. 필수 필드 변경은 v2로 분리하며 구버전 앱과 대기 요청을 검증하기 전까지 v1을 유지한다.

**계산 일치.** [주간 지표](../lib/features/weekly_report/domain/weekly_metrics_calculator.dart)와 [식품 기준량](../lib/features/nutrition/domain/food_entry.dart)을 기준으로 웹에 필요한 식만 TypeScript로 구현한다. kg, g, ml, kcal, 날짜 경계와 반올림 시점을 계약에 적는다. 동일 표본을 Vitest와 Flutter 테스트로 실행해 결과가 다르면 병합을 막는다. [운동 목록](../assets/data/exercises.json)은 CI에서 공개 필드만 추출한다. 웹 빌드에 SQLite 시드나 실제 사용자 데이터를 복사하지 않는다.

### React 화면과 상태 관리

- [Next.js Server Components와 Client Components](https://nextjs.org/docs/app/getting-started/server-and-client-components)를 나눈다. 정적 레이아웃은 서버에서 렌더링하고 로그인, 운동 편집, 타이머는 클라이언트에서 실행한다. Dexie와 브라우저 API는 마운트 후 초기화한다. 사용자별 데이터는 정적 HTML이나 공유 서버 캐시에 넣지 않는다.
- `/login`에서 세션 확인 후 `/today`, `/workout`, `/nutrition`, `/report`, `/settings`를 연다. `@supabase/supabase-js`가 개인 프로젝트 세션과 RPC 호출을 맡는다. 각 요청의 최종 권한은 DB에서 검사한다. 첫 버전에는 같은 요청을 전달하는 Next.js API 서버를 추가하지 않는다.
- TanStack Query 키에 환경·UID·날짜 범위를 넣는다. 운동·식단 저장 확인 후 관련 일간·주간 쿼리를 무효화한다. 계정 전환 시 요청을 취소하고 Query 캐시와 Zustand 편집 상태를 비운다. 새로고침 복구는 Dexie가 맡는다. 쓰기는 전송 큐에서만 재시도하고 Query mutation의 자동 재시도를 끈다.

## 2. 서버와 데이터 흐름

```mermaid
flowchart LR
  P["Vercel / Next.js"] -->|화면과 JS| W["React 브라우저 앱"]
  W <-->|초안과 전송 상태| I["Dexie / IndexedDB"]
  W <-->|로그인과 갱신| A["개인 프로젝트 Auth"]
  W <-->|HTTPS / JWT| R["PostgREST / api RPC"]
  R <-->|사용자별 RLS / 트랜잭션| D[("개인 PostgreSQL")]
  W <-->|검색어와 공개 키만| F["기존 식품 검색 API"]
```

정적 파일은 공개되어도 데이터가 포함되지 않아야 한다. 비공개 범위는 **로그인과 개인 기록 접근**이다. 배포 주소 자체까지 숨겨야 한다면 정적 사이트와 미리보기 주소에 별도 접근 제한을 둔다. 주소 은닉에 권한 검사를 맡기지 않는다.

**로그인.** [신규 가입과 익명 로그인](https://supabase.com/docs/guides/auth/general-configuration)을 끄고 관리자가 등록한 이메일 계정으로 [비밀번호 로그인](https://supabase.com/docs/guides/auth/passwords)을 사용한다. 웹은 로그인 성공 후에만 저장소를 연다. 서버는 검증된 토큰의 `auth.uid()`로 소유자를 결정한다. 클라이언트가 소유자 필드를 보내면 거절한다. 호스팅과 별개로 개인 서버에는 HTTPS만 허용하고 앱에는 프레임 삽입 차단과 허용 출처 기반 CSP를 적용한다. 로그인 만료 시 한 번 갱신하고 실패하면 재로그인 전까지 큐를 멈춘다.

**API 권한.** [Data API](https://supabase.com/docs/guides/api/securing-your-api)에 업무용 스키마 `api`만 노출한다. 테이블은 노출하지 않는 `records`에 둔다. [함수](https://supabase.com/docs/guides/database/functions)는 `security invoker`, 고정된 빈 `search_path`, 완전 수식 이름을 사용한다. PUBLIC과 anon의 실행 권한을 회수하고 authenticated에는 허용한 함수 실행, 필요한 스키마 USAGE와 기초 테이블별 최소 권한만 준다. 원본 테이블은 REST 경로로 열지 않는다. 새 함수의 기본 실행 권한도 회수한다.

모든 개인 테이블에는 [행 단위 보안](https://supabase.com/docs/guides/database/postgres/row-level-security)을 켠다. 읽기·삭제의 USING과 쓰기의 WITH CHECK에 `auth.uid() = user_id`를 적용한다. 권한이 없는 역할은 기본 거부한다. [테이블 소유자나 RLS 우회 역할](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)로 사용자 요청을 수행하지 않는다. 배포용 DB 계정과 사용자의 인증 경로를 분리한다.

**식품 검색.** 별도 HTTP 클라이언트가 기존 `GET /rest/v1/rpc/search_mfds`로 검색어·페이지·필터와 식품용 공개 키만 전송한다. 개인 JWT, 운동 기록, 섭취 일지, 사용자 ID를 보내지 않는다. 입력을 300ms 모아 검색하고 이전 요청 결과는 버린다. 4초가 지나면 재시도와 직접 입력을 제공한다. 실제 저장은 개인 서버에만 한다. 두 프로젝트 간 외래 키나 동시 커밋은 없다.

### 데이터 모델

| 테이블 | 주요 키와 필드 | 불변 조건 |
| --- | --- | --- |
| workout_sessions | PK (user_id, session_id), local_date, tz, started_at, ended_at, version, origin, deleted_at | 세션 UUID, 하루 여러 건 허용. 시작일을 보존하고 시각은 UTC로 저장 |
| workout_sets | PK (user_id, set_id), session_id, position, exercise_id, name_snapshot, kg, reps, rpe, failed, bodyweight | (user_id, session_id) 복합 FK, 세션 내 순번 유일. 같은 중량·횟수도 별도 세트 |
| food_entries | PK (user_id, entry_id), local_date, meal, quantity, unit, basis, nutrients, source, food_code, name_snapshot, version, deleted_at | 양과 기준량은 양수. 영양값과 단위는 저장 시점 기준. 직접 입력은 코드 생략 가능 |
| request_receipts | PK (user_id, request_id), operation, payload_hash, entity_id, result_version, created_at | 중복 실행 방지. 원문과 토큰은 보관하지 않음 |

각 최상위 행의 user_id는 Auth 사용자 UUID를 참조한다. 세션에는 `(user_id, local_date, session_id)`, 식단에는 `(user_id, local_date, entry_id)` 인덱스를 둔다. 삭제되지 않은 행만 조회한다. 삭제 시 자식 세트와 상세 내용을 지우고 최소 삭제 표식과 버전을 남긴다. 주간 합계는 원본으로 재계산한다. 하루 두 세션은 운동 1일, 세션 2회다. UTC 자정이나 탭 복귀로 날짜가 바뀌지 않도록 한다.

### 요청 계약

개인 서버의 `POST /rest/v1/rpc/{함수명}`에 공개 `apikey`, `Authorization: Bearer <access_token>`, [`Content-Profile: api`](https://docs.postgrest.org/en/stable/references/api/schemas.html), `Content-Type: application/json`을 보낸다. 각 함수는 `p_input jsonb` 하나를 받는다. 아래는 새 운동을 완료하는 예다.

```json
{
  "p_input": {
    "request_id": "ab30225c-7185-4df7-b450-4cd0a977f147",
    "session_id": "921a0b07-2cae-404d-af36-f3ad2df8a1cd",
    "expected_version": 0,
    "local_date": "2027-01-12",
    "tz": "Asia/Seoul",
    "started_at": "2027-01-12T08:00:00Z",
    "ended_at": "2027-01-12T08:15:00Z",
    "sets": [{
      "set_id": "00ba7bb8-a230-45e6-8354-49174f624494",
      "position": 1, "name_snapshot": "스쿼트", "kg": 60, "reps": 5
    }]
  }
}
```

| 함수 | 처리와 반환 |
| --- | --- |
| commit_workout_v1 | 세션과 전체 세트 목록을 한 트랜잭션으로 교체한다. 생성은 버전 0, 수정은 직전 서버 버전이 필요하다. 성공 시 entity_id, version, replayed를 반환한다. |
| save_food_v1 | entry_id, 날짜, 식사 구분, 섭취량, 기준 영양값, 요청 ID와 기대 버전을 검증해 저장한다. |
| delete_workout_v1 / delete_food_v1 | 요청 ID, 대상 ID와 버전을 확인하고 삭제를 기록한다. 삭제된 ID로 새로 만들 수 없다. |
| read_diary_v1 | 시작일 포함, 종료일 제외로 최대 31일을 읽는다. 날짜와 ID 순서로 페이지를 나누고 각 기록의 버전을 돌려준다. 일간·주간 화면과 내보내기가 공유한다. |

쓰기 시 먼저 동일 사용자와 요청 ID의 처리 이력을 확인한다. 서버가 연산명과 정규화한 입력으로 해시를 계산한다. 같은 요청이면 기존 결과를 반환하고 다른 내용이면 충돌로 처리한다. 새 요청은 유일 키로 선점하고 동시 요청은 선점한 트랜잭션이 끝난 뒤 결과를 확인한다. 세션 생성은 고유 키, 변경은 기대 버전 조건부 갱신으로 보호한다. 세트 한 행이라도 실패하면 처리 이력까지 롤백한다. 같은 세션에 다른 요청 ID로 생성이 들어와도 두 번 기록하지 않는다.

입력 오류는 수정 요청, 미인증은 재로그인, 권한 오류는 전송 중지, 버전 충돌은 서버본과 임시본 비교로 처리한다. RPC의 업무 오류는 고정된 오류 코드로 구별하고 SQL 원문은 사용자에게 표시하지 않는다. 429·5xx·연결 실패에만 같은 요청 ID로 1초부터 최대 60초까지 지수 지연과 무작위 편차를 적용한다. Retry-After가 있으면 우선한다.

### 연결이 끊기거나 계정이 바뀔 때

1. 입력할 때마다 환경·UID·세션별로 초안과 타이머 기준 시각을 저장한다. 완료 시 변하지 않는 요청 본문과 ID를 같은 Dexie 트랜잭션으로 큐에 넣고 **전송 대기**로 표시한다. 브라우저가 닫힌 동안 백그라운드 실행을 가정하지 않는다.
2. 저장 시점, 앱 재시작, 탭 복귀, 네트워크 복구 때 같은 계정의 큐만 처리한다. 세션별 순서를 지키고 짧은 임대로 한 탭이 전송한다. 서버 확인 후에만 큐를 지우고 **저장 완료**로 바꾼다. 응답이 사라지면 같은 ID로 재전송한다. 재전송 결과는 서버에서 다시 조회해 최신 버전을 확인한다.
3. 충돌 시 임시본을 다운로드하거나 최신본으로 다시 편집한다. 대기 중인 데이터는 주간 확정 합계에서 제외한다. [브라우저 저장소](https://developer.mozilla.org/en-US/docs/Web/API/Storage_API/Storage_quotas_and_eviction_criteria)가 차단되거나 가득 차면 명시적으로 경고하고 온라인 저장 또는 파일 내보내기를 제공한다. 사이트 데이터 삭제 시 미전송분은 복구할 수 없다.
4. 계정 전환 시 전송을 중단하고 화면 캐시와 이전 요청 응답을 폐기한다. 로그아웃 전 미전송분은 전송·내보내기·명시적 폐기 중 선택하게 한다. 정리 후 해당 UID의 로컬 데이터를 지운다. 인증 만료는 로그아웃과 구분해 원래 계정의 재로그인을 기다린다. Dexie 스키마 변경은 추가형으로 진행하고 이전 웹 버전이 새 DB를 열지 못할 때 큐를 초기화하지 않는다. 복구용 내보내기와 호환 빌드를 제공한다.

## 3. 단일 저장소의 CI/CD

한 PR에 여러 영역 변경이 있으면 해당 검사를 모두 실행한다. 항상 실행하는 경로 판별 작업과 최종 결과 작업을 두고 최종 결과를 필수 검사로 지정한다. 관련 작업의 실패·취소·예상 밖 건너뛰기는 실패로 처리한다. 경로 판별에 실패하면 전체 검사를 실행한다.

| 변경 경로 | 필수 검사와 배포 범위 |
| --- | --- |
| `apps/web/**` | 웹 정적 검사, 단위 테스트, 빌드와 E2E 후 Vercel 후보만 생성 |
| `shared/**`, 운동 카탈로그, 관련 변환 스크립트 | 웹과 Flutter 양쪽에서 같은 계약·표본 검증. 변경된 계약은 DB 통합 시험도 실행. 모바일 출시는 별도 승인 |
| `infra/records/**` | 빈 DB와 이전 버전에서 재현, RLS와 RPC 검증, 웹 및 모바일 계약 회귀. 운영 적용은 전용 승인 작업에서만 실행 |
| `lib/**`, `android/**`, `test/**`, 루트 Flutter 의존성 | Android 테스트와 디버그 빌드. 공유 계산의 기준 구현을 수정하면 웹 표본도 확인 |
| `backend_ai/**` 또는 `render.yaml` | FastAPI 테스트와 기존 Render 배포 경로 유지. 웹 배포와 분리 |
| 기존 `supabase/**` | 기존 기능별 검사만 수행. 개인 DB 배포 작업에서 제외 |
| 워크플로·배포 스크립트 | 관련 작업 전체 재검사. 문서만 바뀌면 링크·형식 검사만 수행 |

**개발은 로컬, 스테이징은 합성 데이터 전용, 운영은 개인 기록 전용**으로 분리한다. 식품 운영 서버는 배포 대상에 포함하지 않는다. [Supabase 환경별 마이그레이션](https://supabase.com/docs/guides/deployment/managing-environments)을 `infra/records`에서만 실행한다. 별도 프로젝트 수와 비용은 생성 전 확인한다. 예산이 부족하면 로컬 Supabase와 격리된 CI 환경에서 먼저 검증하고 운영 데이터가 든 프로젝트를 테스트용으로 돌려쓰지 않는다.

| 실행 시점 | 실행할 작업 | 실패 시 동작 |
| --- | --- | --- |
| PR · web-ci | 잠금 파일로 설치 → 정적 검사·Vitest → 관련 DB와 계약 검사 → Next.js 빌드 및 Playwright | 실패 시 병합 차단. 외부 PR에는 운영·배포 키를 제공하지 않는다. |
| main 병합 · web-stage | 병합 SHA 재검사 → 스테이징 DB 확장 → Vercel Preview 배포 → 합성 계정 E2E → SHA·배포 ID·DB 버전 기록 | 실패한 SHA는 후보에서 제외한다. |
| 수동 승인 · web-release | 통과한 SHA와 운영 백업 확인 → 호환 DB 변경과 구버전 시험 → 도메인을 연결하지 않은 운영 후보 배포 → 전용 계정 검증 → 같은 배포 ID 승격 | 후보 실패 시 기존 운영 도메인을 유지한다. 전환 후 오류는 직전 배포로 복구한다. |
| 배포 후 | 30분 집중 점검, 다음 영업일 재확인. 버전·배포 ID·백업 시각·롤백 대상 기록 | 접근 위반·저장 유실은 즉시 쓰기 차단. 나머지 오류는 아래 기준으로 대응 |

### 빌드 재현과 운영 승격

- 웹은 검증된 Node.js LTS, pnpm, Vercel CLI 버전을 고정하고 `apps/web/pnpm-lock.yaml`을 추적한다. `apps/web`에서 `pnpm install --frozen-lockfile`, `pnpm exec eslint .`, `pnpm exec tsc --noEmit`, `pnpm exec vitest run`, `pnpm build` 순서로 실행한다. 빌드 서버를 기동하고 `pnpm exec playwright test`를 실행한다. Android는 Flutter 도구와 잠금 파일을 별도로 관리한다.
- GitHub Actions만 배포를 시작한다. Vercel의 중복 Git 자동 배포는 사용하지 않는다. CI에서 `apps/web`과 검증된 공개 생성물만 별도 작업 디렉터리에 준비하고 그 디렉터리를 Vercel 프로젝트 루트로 배포한다. 레포 전체, 테스트 표본, APK, 원시 DB, 백업과 비밀 파일 업로드를 금지한다. Render를 종료할 때까지 keep-warm을 유지한다.
- [Next.js의 `NEXT_PUBLIC_` 값](https://nextjs.org/docs/app/guides/environment-variables)은 빌드 때 고정된다. 브라우저에는 개인·식품 프로젝트별 URL과 공개 키, 릴리스 ID만 전달한다. Preview는 스테이징 개인 DB만, Production은 운영 개인 DB만 허용한다. 식품 서버와 개인 서버가 같거나 예상 환경과 다르면 빌드를 중단한다. 관리 키와 DB 접속 문자열은 웹 빌드에 전달하지 않는다.
- Preview 검증을 통과한 **동일 커밋**으로 운영 설정을 적용해 [`vercel --prod --skip-domain`](https://vercel.com/docs/cli/deploy)을 실행한다. 이 후보는 운영 DB에 연결되므로 전용 계정의 합성 기록만 쓰고 정리한다. 운영 대상·커밋·DB 버전을 재확인한 뒤 [`vercel promote <deployment-id>`](https://vercel.com/docs/deployments/promoting-a-deployment)로 방금 검증한 **동일 운영 배포**에 도메인을 연결한다. Preview와 운영 빌드의 환경 차이를 별도로 검증한다.
- 정적 해시 자산만 장기 캐시한다. 인증 토큰과 개인 응답은 서비스 워커나 공용 캐시에 남기지 않는다. 이미 열린 탭에는 미전송 기록을 처리한 뒤 새 버전을 열도록 안내한다.
- [GitHub Actions 보안 지침](https://docs.github.com/en/actions/reference/security/secure-use)에 따라 외부 Action은 전체 커밋 SHA로 고정한다. 기본 권한은 contents 읽기, 배포 작업만 최소 범위 토큰을 사용한다. PR 취소는 허용하되 운영은 단일 동시성 그룹에서 실행 중 취소를 금지한다. 오래된 후보는 승격 직전에 다시 차단한다.
- 운영은 보호된 main에서 `workflow_dispatch`로 명시적 승격한다. [GitHub 환경 보호 규칙](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)은 요금제와 저장소 공개 범위에 맞춰 사용한다. 환경별 비밀 격리가 지원되지 않으면 운영 자격 증명은 CI에 저장하지 않고 검증한 산출물을 관리자 환경에서 승격한다.

### 출시를 막는 테스트

| 시나리오 | 합격 기준 |
| --- | --- |
| 사용자 A·B와 미인증 호출 | 타인 행 읽기·수정·삭제·자식 삽입 0건. 식품 호출의 개인 토큰 0건. 가입 차단 확인 |
| 같은 요청 동시 10회, 응답 유실 후 새로고침 | 세션 1개, 세트 수와 주간 볼륨 정확. 잘못된 세트 포함 시 부분 저장 0건 |
| 두 기기 수정, 탭 2개, 삭제 후 지연 전송 | 구버전 덮어쓰기와 삭제 기록 부활 0건. 충돌 내용을 사용자가 복구 가능 |
| 자정 통과·주 경계·식품 장애 | 운동 시작일 유지. 60kg × 5회 2세트는 600kg. 100g당 200kcal인 식품 150g은 300kcal. 검색 장애 중 수동 저장 성공 |
| 화면과 실제 입력 | 360·390·1280px, Android Chrome과 iOS Safari에서 한글 검색, 숫자 키보드, 뒤로 가기, 화면 꺼짐 후 타이머 복귀 확인 |
| Android 회귀 | [세션 커밋](../test/core/workout_session_commit_test.dart), [소유권·날짜](../test/core/workout_session_ownership_date_lock_test.dart), [식단](../test/features/nutrition/domain/food_entry_test.dart), [주간 지표](../test/features/weekly_report/domain/weekly_metrics_calculator_test.dart) 통과. 공통 계약·표본 변경 시 Android 디버그 빌드 확인 |
| 변경 전후 호환 | 이전 웹 버전과 신규 DB, 신규 웹과 신규 DB 모두 조회·저장 성공. 직전 웹 복구 및 격리 DB 복원 훈련 통과 |

Playwright는 React 화면의 표준 폼 레이블과 접근성 역할로 요소를 찾는다. 실제 키보드와 포커스 이동, 새로고침 직후 렌더링 오류, 클라이언트 전환 중 이전 계정 노출 여부를 확인한다. 화면과 API 재조회 결과를 대조한다.

## 4. 장애 대응과 데이터 보존

**관측과 경보.** 첫 목표는 정상 네트워크에서 저장 응답 p95 2초 이내다. 초기에는 표본이 적으므로 5분 간격 합성 조회와 배포 직후 전용 계정의 쓰기·읽기·삭제를 병행한다. 2회 연속 실패, 5분간 20건 이상 중 저장 오류 5% 이상, 최근 백업 24시간 초과 시 운영자에게 알린다. 서버 오류는 Supabase 로그에서 확인하고 정기 점검은 별도 Actions 작업으로 실행한다. 초기 알림 채널은 실패한 워크플로의 GitHub 알림으로 정한다. 10분 이상 대기한 요청은 해당 화면에도 경고한다. 버전·오류 분류·시간·지연·요청 ID만 진단에 사용한다. 토큰, 이메일, 검색어, 세트 값, 식사 내용과 전체 요청 본문은 로그에서 제외한다.

**복구 순서**

1. 저장 유실·다른 계정 노출이 한 건이라도 확인되면 해당 RPC 실행 권한을 서버에서 즉시 회수한다. 노출은 읽기도 차단한다. 브라우저 큐를 삭제하지 않는다. 장애 시작 시각, 릴리스 ID, 마지막 정상 요청을 남긴다.
2. 화면 장애는 [Vercel Instant Rollback](https://vercel.com/docs/instant-rollback)으로 직전 정상 운영 배포에 도메인을 되돌린다. DB와 브라우저 저장소는 별개로 유지되므로 이전 버전에서 새 데이터와 전송 대기열을 읽는지 확인한다. 첫 출시는 도메인 전환 전 점검 페이지를 준비한다. 웹 복구 목표는 15분이다.
3. DB 변경은 테이블·열·함수 추가 → 데이터 보완 → 앱 전환 → 호환 기간 종료 후 별도 제거 순으로 진행한다. 기존 열 삭제와 타입 변경은 같은 릴리스에 넣지 않는다. DB 오류는 보정 마이그레이션으로 수정한다. 운영 DB 초기화나 자동 역마이그레이션은 금지한다.
4. [백업 정책](https://supabase.com/docs/guides/platform/backups)을 확인하고 매일 별도 저장소에 암호화된 논리 백업을 남긴다. 관리형 백업이 없는 경우에도 수행한다. 스키마, 기록, 처리 이력과 Auth UID 복구 절차를 포함한다. 저장소 접근 권한과 복호화 키를 분리하고 14일 후 만료시킨다. CI 로그·일반 빌드 산출물에는 넣지 않는다.
5. 데이터 손상 시 격리 DB에 복원하고 소유자 매핑·건수·합계·RLS를 대조한다. 정상 기록을 보존하며 누락분만 병합하고 삭제 요청을 재적용한다. 쓰기 재개 전 두 계정과 대기열 재전송을 확인한다. 목표는 최대 손실 구간 24시간, DB 복구 4시간 이내다. 실제 훈련에서 측정하며 백업 이후의 미복구 가능성을 안내한다.

**비용과 운영 한계.** 첫 비용 항목은 Vercel 이용량, 개인 DB와 스테이징 프로젝트, 백업 보관, CI 실행 시간이다. 기존 무료 프로젝트의 여유나 신규 무료 할당을 전제하지 않는다. 운영 전 한도, 비활성 정지 조건, 백업과 복구 가능 여부를 확인한다. 용량 70%에서 원인을 점검하고 85%에서 신규 사용자 확대를 보류한다. 안정적 가동이나 더 짧은 손실 구간이 필요해지면 관리형 백업·시점 복구 비용부터 검토한다.

## 5. 테스터 확보 후 Android 연동

- 웹 첫 저장 전에 서버 보관 항목, 삭제와 내보내기, 미전송분 유실 가능성을 안내한다. 개인 기록 API에는 체성분, GPS 경로, 건강 플랫폼 원본과 캘린더 원문을 받지 않는다. 삭제 요청 시 관리자 경로에서 계정과 관련 기록을 제거하고 백업 만료 및 복원 후 재삭제 절차를 남긴다.
- 내보내기는 계약 버전, 계정 구분, 세션·세트·식단 UUID, 시간대, 단위, 출처, 수정 버전을 포함하는 JSON으로 제공한다. 토큰은 제외한다. 기존 Android 사용자는 로그인 전에 원래 기기 기록을 계속 쓸 수 있다.
- Android 연동은 사용자 확인 후 가져오기로 시작한다. 기존 SQLite를 백업하고 별도 매핑 테이블에 계정·원격 UUID·버전·로컬 행 ID를 기록한다. 날짜·이름·중량만으로 중복을 판정하지 않는다. 같은 파일 두 번 가져오기와 다른 사용자 거절을 검증한다. 예전 동기화 경로와 신규 RPC의 이중 쓰기를 막는다.
- 테스터 모집 후에도 웹 데이터를 보존한다. Android에서 같은 계약으로 조회·저장·삭제와 기기 전환을 검증한 뒤 운영 방식을 재결정한다. 주소 폐쇄나 기존 기록 일괄 업로드는 이 계획에 포함하지 않는다.

## 6. 제작 일정

2026년 12월 28일부터 2027년 2월 1일까지 평일 22회, 총 63시간을 편성했다. 자동화 도구를 활용하는 1인의 작업 예산이며 일정은 추정치다. React 화면 구현과 계산식 이식이 지연될 경우를 고려한다. 1월 12일에 기기 간 저장이 미완료라면 식단을 수동 입력으로 축소하고 리포트를 기본 합계로 제한한다. 사용자 격리, 중복 방지, 백업 복원 시험은 유지한다.

| 날짜 | 시간 (KST) | 작업 | 완료 기준 |
| --- | --- | --- | --- |
| 2026-12-28 | 16:30–18:30 | React 모노레포 구성과 공통 데이터 정의 | 새 체크아웃에서 웹만 설치·빌드할 수 있고 기존 Android 경로와 빌드 설정은 유지된다. |
| 2026-12-29 | 16:30–18:30 | React 첫 화면과 모바일 운동 입력 + 어드민 페이지 제작 | 360px 모바일과 PC에서 한글·숫자 입력이 잘리지 않고 새로고침 시 렌더링 오류가 없다. |
| 2026-12-30 | 16:30–18:30 | GitHub Actions 경로별 검사 자동화 | 웹만 바꾸면 모바일 배포가 실행되지 않는다. 공통 표본의 불일치나 웹 빌드 실패는 병합을 막는다. |
| 2027-01-04 | 16:30–18:30 | 개인 기록용 Supabase 환경 분리 | 빈 DB를 재현할 수 있고 Preview에서 운영 개인 DB를 지정하면 빌드가 실패한다. |
| 2027-01-05 | 16:30–18:30 | 로그인과 계정 전환 | 미등록 가입이 막히고 계정 전환 직후에도 직전 사용자의 기록과 대기 요청이 노출되지 않는다. |
| 2027-01-06 | 16:30–18:30 | 운동·식단 테이블과 접근 정책 | 타인 세션에 세트를 붙일 수 없고 익명 접근·원본 REST 호출이 차단된다. 생성 타입과 실제 스키마가 일치한다. |
| 2027-01-07 | 16:30–18:30 | 운동 저장 API와 중복 방지 | 동일 요청 10회가 세션 하나로 남고 잘못된 세트가 포함되면 전체 작업이 취소된다. |
| 2027-01-08 | 16:30–18:30 | 조회 API와 사용자 분리 테스트 | 다른 계정의 조회·수정·삭제가 거부되고 하루 두 세션이 각각 표시된다. |
| 2027-01-11 | 16:30–18:30 | React 운동 입력과 Dexie 초안 복구 | 새로고침과 화면 잠금 후에도 세트·시작일·남은 휴식 시간이 복구된다. |
| 2027-01-12 | 16:30–18:30 | 운동 저장부터 다른 기기 조회까지 | 휴대폰에서 완료한 세션을 PC에서 조회할 수 있고 저장 버튼을 두 번 눌러도 중복되지 않는다. |
| 2027-01-13 | 13:30–17:30 | 오프라인 재전송과 충돌 처리 | 두 탭에서 재전송해도 한 번만 저장된다. 충돌 시 두 버전을 보존하고 다른 계정으로 전송하지 않는다. |
| 2027-01-14 | 13:30–17:30 | 식품 검색과 식단 일지 | 개인 JWT가 식품 서버로 나가지 않는다. 검색 장애 중에도 수동 입력과 수정·삭제가 가능하다. |
| 2027-01-15 | 13:30–17:30 | React 주간 리포트와 Android 집계 대조 | Dart와 TypeScript 결과가 일치하고 전송 대기 중인 기록을 이중 합산하지 않는다. |
| 2027-01-20 | 13:30–17:30 | 개인정보 처리와 기록 내보내기 | 내보낸 파일에 토큰이 없고 원본 건수·합계가 일치한다. 삭제한 기록은 재전송해도 되살아나지 않는다. |
| 2027-01-21 | 13:30–17:30 | Vercel Preview와 운영 승격 자동화 | Preview와 운영 설정의 혼용, 중복 배포, 검사 실패 시 승격이 차단된다. 자동 Git 배포와 Actions가 중복 실행되지 않는다. |
| 2027-01-22 | 13:30–17:30 | Playwright 통합 테스트와 오류 알림 | 입력 영역이 가리지 않고 브라우저 오류와 전송 지연을 감지한다. 로그에 토큰이나 개인 기록이 없다. |
| 2027-01-25 | 13:30–17:30 | DB 복원과 Vercel 롤백 훈련 | 구버전 조회·저장과 대기 요청 복구를 확인하고 웹 복구 시간, DB 복원 시점, 검증 건수를 기록한다. |
| 2027-01-26 | 13:30–17:30 | 결함 수정과 출시 후보 확정 | 출시 차단 결함이 없고 후보 SHA, Preview 배포 ID, DB 버전과 복구 대상을 기록한다. |
| 2027-01-27 | 13:30–17:30 | 운영 환경 점검과 출시 리허설 | 식품·스테이징·운영 대상이 구분되고 권한·중복·복원 검사를 모두 통과한다. 실패하면 출시를 보류한다. |
| 2027-01-28 | 13:30–17:30 | React 웹 비공개 출시 및 초기 관찰 | 운영 주소에서 로그인·저장·재조회를 확인하고 30분 이상 관찰한다. 유실·권한 사고 시 서버 접근을 차단하고 복구한다. |
| 2027-01-29 | 13:30–14:30 | 출시 다음 날 안정성 점검 | 누락·중복 의심 건을 대조하고 미해결 결함에 재현 절차와 후속 작업을 남긴다. |
| 2027-02-01 | 13:30–15:30 | React 웹 안정화와 Android 연동 준비 | 같은 표본을 두 번 가져와도 중복이 없고 기존 기기 기록을 덮지 않는다. 테스터 확보 후 연동 조건을 기록한다. |
