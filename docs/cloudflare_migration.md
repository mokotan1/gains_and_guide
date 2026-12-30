# Gains & Guide의 Cloudflare 이전 계획

**2026-12-30** [정적 미리보기](https://gains-guide-web-preview.gains-guide.workers.dev/)에 `main`의 `2df118d`를 게시했다. 로그인·동기화·운영 DB 연결은 비활성화했다. 운영 웹은 Vercel에 유지하고 운영 API, DNS, Render 및 기존 데이터는 변경하지 않았다. 아래 `example.com`은 예시다.

[API 스테이징](https://gains-guide-api-staging.gains-guide.workers.dev/)은 싱가포르 Neon 프로젝트 하나 안에서 식품과 기록을 별도 DB로 분리하고 Hyperdrive 두 개로 연결한다. 시험식품 조회와 가상 계정 간 기록 격리를 확인했다. [합성 데이터 검증 절차](../apps/api/README.md#합성-데이터-전용-스테이징)는 실제 로그인 및 운영 데이터 이관과 별개다.

식품 보강 작업은 별도 관리한다. 위 미리보기에는 새 프랜차이즈 메뉴와 조리 음식 JSON이 포함되지 않는다. 이후 공개 후보는 검색용 데이터만 검증하고 1회량 미확인 값은 `null`로 유지한다. 조사 원장, 보류 자료, 복구 SQL과 원본 SQLite는 웹에 게시하지 않는다.

앱 업데이트 없이도 서버를 교체할 수 있도록 먼저 자체 도메인과 API 계약을 고정한다. 그다음 웹, 식품, 개인 기록 순서로 이전한다. 어떤 단계에서도 사용자 한 명의 같은 기록을 두 서버에 동시에 쓰지 않는다.

## 현재 구조와 목표

| 영역 | 지금 사용하는 경로 | 이전할 곳 |
| --- | --- | --- |
| Android | Flutter와 기기 DB, 선택적 계정 동기화 | 기기 저장과 오프라인 동작을 유지하고 원격 API 주소를 빌드 설정으로 분리 |
| 웹 | Next.js 정적 빌드 → Vercel | `www.example.com` → [Workers Static Assets](https://developers.cloudflare.com/workers/static-assets/) |
| 식품·바코드 | 공개 카탈로그와 [식품 함수](../supabase/functions/) | 같은 API 도메인의 식품 경로를 통해 제공. 원본 데이터와 개인 기록은 분리 |
| 개인 기록 | [별도 Supabase 프로젝트](../infra/records/README.md)와 Auth | 기존 인증과 DB를 유지하며 [기록 전송 계약](../shared/api-contracts/record-exchange-v1.md) 유지 |
| 파일 | 앱과 웹에 필요한 정적 자료를 빌드에 포함 | 대용량 공개 자료가 필요할 때만 R2와 `cdn.example.com` 도입 |

```mermaid
flowchart TD
    Browser[브라우저] --> Site[www.example.com · 정적 웹]
    Browser --> API[api.example.com · Workers와 Hono]
    Phone[Flutter 앱] --> API
    Phone --> Device[기기 DB와 전송 대기열]
    API --> Auth[토큰 검증]
    API --> Foods[공개 식품 조회]
    API --> Records[개인 기록]
    Foods --> FoodDB[(식품 전용 PostgreSQL)]
    Records --> Personal[(개인 기록 전용 PostgreSQL)]
```

PostgreSQL의 기존 함수와 권한 정책을 유지한다. [Hyperdrive](https://developers.cloudflare.com/hyperdrive/)는 기존 DB 연결을 관리한다. 각 DB에 전용 역할을 사용한다. [D1](https://developers.cloudflare.com/d1/)은 SQLite 문법을 사용하므로 현재 PostgreSQL 스키마를 그대로 옮길 수 없다.

## 1. 이전 전에 정리한 코드

- AI 코칭, 추천, 기억 저장 API와 모델 초기화, 학습 도구, Pinecone 수동 작업을 제거했다. 이전 구현은 [정리 전 커밋](https://github.com/mokotan1/gains_and_guide/tree/2e31d09615f0eeb74589c6f1642714bbc21c5c5e/backend_ai)에 남아 있다. 운영 반영 전에 구버전 앱과 외부 호출자의 `/chat`, `/recommend`, `/memory` 사용 여부를 확인한다. 코드를 제거해도 기존 외부 저장 데이터나 키는 삭제되지 않는다.
- 새 앱의 기본 API 설정과 프로필에서 Render와 시즌 대회를 제외했다. 기존 FastAPI와 구버전 계약은 로컬 비교용으로 보관한다. 배포용 Worker에는 `/strength`, `/competition`, `/auth/anonymous`를 등록하지 않는다.
- 웹 운동명은 [앱의 표시명](../lib/core/data/exercise_name_ko.dart)에서 [내보내기 도구](../scripts/export_exercise_names.dart)로 생성한다. CI가 두 목록의 일치를 검사한다. 웹 빌드에는 Python 서버 소스가 필요 없다.
- [빌드 대상 설정](../apps/web/scripts/build-target.ts)으로 호스팅 업체와 무관하게 미리보기를 지정한다. 개인용 명령과 미리보기의 조합은 거부한다.

## 2. 도메인과 웹

1. 소유권이 확인된 도메인의 기존 DNS 레코드와 메일 설정을 보관한다. [Workers 사용자 지정 도메인](https://developers.cloudflare.com/workers/configuration/routing/custom-domains/)을 연결할 때 기존 서비스와 레코드가 겹치지 않는지 확인한다.
2. [웹 빌드](../apps/web/README.md)에서 `GG_PREVIEW=1`, `GG_PUBLIC_EXPORT=1`을 지정하고 `pnpm build`를 실행한다. `out/`의 공개 파일만 미리보기에 올린다. 로그인·복구와 서버 전송이 비활성화되고 `generated/food-api.json`이 `{}`인지 확인한다.
3. 새 도메인은 브라우저에서 별도 저장 공간을 쓴다. 기존 주소에서 오프라인 초안과 전송 대기 건수를 확인하고 동기화 또는 내보내기·복원 경로를 먼저 제공한다. 미전송 데이터가 남을 수 있는 동안 기존 주소로의 접근을 유지한다.
4. [Android 로그인 복귀 주소](../lib/features/records/data/records_oauth.dart), [웹 인증 검사](../apps/web/src/lib/records-auth.ts), [로그인 제공자 설정](records_social_login.md)의 허용 주소를 함께 갱신한다. 기존 앱도 로그인할 수 있도록 전환 기간에 두 주소를 정확히 허용한다.
5. 실제 전환 전에는 별도 스테이징에서 합성 계정으로 가입, 로그인, 비밀번호 복구, 로그아웃, 계정 전환을 검증한다. 정적 미리보기만으로 이 단계가 통과되지는 않는다.

## 3. API를 기능별로 교체

| 순서 | 작업 | 전환 조건 |
| --- | --- | --- |
| 식품 | [웹 조회](../apps/web/src/lib/food-catalog.ts)와 [Flutter 조회](../lib/features/nutrition/data/food_search_repository.dart)에서 Supabase 전용 REST·함수 경로를 분리 | 카탈로그 검색, 다음 페이지, 바코드 후보, 오프라인 조회가 같은 결과를 반환 |
| 기록 | [Android 전송](../lib/features/records/data/records_api.dart)과 웹의 개인 기록 저장소에 동일한 계약 적용 | 네트워크 재시도·중복·충돌·삭제·복원을 검증하고 계정 전환 시 다른 사용자의 데이터가 보이지 않음 |
| 인증·DB | 기존 계정 UUID와 Supabase Auth를 유지하고 기록 접근을 검증 | 계정 전환과 복원 검증 완료. 소유권이 확인되지 않은 계정은 합치지 않음 |


## 4. 합성 데이터로 전환 연습

1. [식품 역할](../infra/worker/README.md)과 [기록·인증 구성](../infra/records/worker/README.md)을 별도 PostgreSQL에 준비한다. 각 DB에 전용 로그인을 부여하고 Hyperdrive 쿼리 캐시는 끈다.
2. 공개 카탈로그와 C005 원본의 건수·샘플을 대조하고 검색 인덱스를 새로 만든다.
3. 기록은 인증 사용자 UUID가 먼저 복원돼야 한다. `daily_metrics` 다음에 `set_timing`을 넣고 `exchange_records`, `metric_receipts`, `exchange_receipts`까지 함께 옮긴다. 계정별 건수·버전·삭제 상태를 대조한다. 이전 전송을 다시 보내도 중복 생성되거나 더 최근 변경이 덮이지 않아야 한다. 인증 사용자 UUID가 달라졌다면 쓰기를 열지 않는다.
4. [Worker 구성](../apps/api/README.md)으로 웹과 앱을 빌드하고 계정 두 개로 교차 로그인, 재시도·충돌·복원, 식품과 바코드 조회를 확인한다. 실제 전환 시 이전 서버와 새 서버에서 동시에 쓰기를 허용하지 않는다.
5. 이전 테이블 직접 업로드를 선택적으로 사용하던 설치가 있는지 확인한다. Worker는 Health Connect 유산소 기록을 기기에만 보관한다. 해당 원격 복제에 의존하는 설치는 전환 대상에서 제외한다.

## 5. 배포와 복구

- **PR**  [GitHub Actions](../.github/workflows/ci.yml)가 변경 범위별 테스트와 정적 미리보기 파일을 생성한다. 웹 변경 시 [Cloudflare 배포 리허설](ci_cd.md)까지 통과해야 `CI Gate`가 성공한다. PR과 일반 푸시에서는 업로드하지 않는다.
- **전환**  향후 GitHub Actions 한 곳에서만 배포를 시작한다. 통과한 커밋, 빌드 대상, 배포 ID와 DB 버전을 기록한다. 승인한 후보만 운영에 연결하고 DB 변경은 구버전과 호환되게 먼저 확장한다.
- **복구**  로그인 실패, 기록 유실·중복 또는 권한 오류가 확인되면 해당 쓰기를 중지한다. 직전 웹과 API로 트래픽을 돌리고 마지막 정상 시점 이후의 쓰기를 대조한다. 복원 후 같은 재시도 요청이 기록을 중복 생성하지 않는지 확인한다.
- **종료**  구버전의 대체 식품 검색과 익명 인증 사용 여부를 확인하고 Render 서비스와 예약 호출을 별도로 종료한다. Vercel 종료 전에는 기존 주소에 남은 미전송 자료와 복원 경로를 확인한다. Supabase 인증과 두 DB는 유지한다.
