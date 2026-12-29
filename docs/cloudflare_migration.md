# Gains & Guide의 Cloudflare 이전 계획

**상태**  웹 배포 리허설과 [대회·식품·인증·기록 Worker 및 플레이 테스트](../apps/api/README.md)를 구현했다. 운영 DNS, 서버, 데이터베이스는 아직 전환하지 않았다. 아래 `example.com`은 예시다.

앱 업데이트 없이도 서버를 교체할 수 있도록 먼저 자체 도메인과 API 계약을 고정한다. 그다음 웹, 대회, 식품, 개인 기록 순서로 이전한다. 어떤 단계에서도 사용자 한 명의 같은 기록을 두 서버에 동시에 쓰지 않는다.

## 현재 구조와 목표

| 영역 | 지금 사용하는 경로 | 이전할 곳 |
| --- | --- | --- |
| Android | Flutter와 기기 DB, 선택적 계정 동기화 | 기기 저장과 오프라인 동작을 유지하고 원격 API 주소를 빌드 설정으로 분리 |
| 웹 | Next.js 정적 빌드 → Vercel | `www.example.com` → [Workers Static Assets](https://developers.cloudflare.com/workers/static-assets/) |
| 대회 | [FastAPI](../backend_ai/main.py) → PostgreSQL | `api.example.com` → [TypeScript와 Hono 기반 Worker](https://developers.cloudflare.com/workers/framework-guides/web-apps/more-web-frameworks/hono/) |
| 식품·바코드 | 공개 카탈로그와 [식품 함수](../supabase/functions/) | 같은 API 도메인의 식품 경로를 통해 제공. 원본 데이터와 개인 기록은 분리 |
| 개인 기록 | [별도 Supabase 프로젝트](../infra/records/README.md)와 Auth | 인증과 DB 호스팅을 각각 교체할 수 있도록 [기록 전송 계약](../shared/api-contracts/record-exchange-v1.md) 유지 |
| 파일 | 앱과 웹에 필요한 정적 자료를 빌드에 포함 | 대용량 공개 자료가 필요할 때만 R2와 `cdn.example.com` 도입 |

```mermaid
flowchart TD
    Browser[브라우저] --> Site[www.example.com · 정적 웹]
    Browser --> API[api.example.com · Workers와 Hono]
    Phone[Flutter 앱] --> API
    Phone --> Device[기기 DB와 전송 대기열]
    API --> Auth[토큰 검증]
    API --> Foods[공개 식품 조회]
    API --> Competition[시즌과 랭킹]
    API --> Records[개인 기록]
    Competition --> PG[(PostgreSQL)]
    Records --> Personal[(개인 기록 전용 PostgreSQL)]
```

PostgreSQL의 기존 함수와 권한 정책을 유지한다. [Hyperdrive](https://developers.cloudflare.com/hyperdrive/)는 기존 DB 연결을 관리한다. DB 자체를 이전하는 작업은 따로 필요하다. [D1](https://developers.cloudflare.com/d1/)은 SQLite 문법을 사용하므로 현재 PostgreSQL 스키마를 그대로 옮길 수 없다.

## 1. 이전 전에 정리한 코드

- AI 코칭, 추천, 기억 저장 API와 모델 초기화, 학습 도구, Pinecone 수동 작업을 제거했다. 이전 구현은 [정리 전 커밋](https://github.com/mokotan1/gains_and_guide/tree/2e31d09615f0eeb74589c6f1642714bbc21c5c5e/backend_ai)에 남아 있다. 운영 반영 전에 구버전 앱과 외부 호출자의 `/chat`, `/recommend`, `/memory` 사용 여부를 확인한다. 코드를 제거해도 기존 외부 저장 데이터나 키는 삭제되지 않는다.
- Render의 경로는 [배포 설정](../render.yaml)과 맞춰 유지했다. `/strength`와 호환 경로 `/competition`, `/auth/anonymous`, `/foods/search`를 남겼다. 인증 설정과 DB 연결이 빠진 경우의 동작은 [API 테스트](../backend_ai/tests/test_api.py)로 확인한다.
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
| 대회 | [Flutter 대회 요청](../lib/features/big3_competition/data/big3_competition_repository_impl.dart)의 메서드·경로·상태 코드와 응답을 고정하고 Worker에서 구현 | 시즌 없음, 닉네임 중복, 참여 취소, 비공개 순위, 동점 및 중복 제출의 기존 결과가 일치 |
| 식품 | [웹 조회](../apps/web/src/lib/food-catalog.ts)와 [Flutter 조회](../lib/features/nutrition/data/food_search_repository.dart)에서 Supabase 전용 REST·함수 경로를 분리 | 카탈로그 검색, 다음 페이지, 바코드 후보, 오프라인 조회가 같은 결과를 반환 |
| 기록 | [Android 전송](../lib/features/records/data/records_api.dart)과 웹의 개인 기록 저장소에 동일한 계약 적용 | 네트워크 재시도·중복·충돌·삭제·복원을 검증하고 계정 전환 시 다른 사용자의 데이터가 보이지 않음 |
| 인증·DB | 익명 계정의 기존 식별자와 로그인 계정의 연결 방식을 검증한 뒤 인증과 PostgreSQL 호스팅을 각각 이전 | 백업 복원 연습과 데이터 대조 완료. 소유권이 확인되지 않은 계정은 합치지 않음 |

[대회 마이그레이션](../supabase/migrations/006_strength_competition.sql)의 행 단위 보안 예시는 주석 상태다. 실제 적용 상태를 따로 확인한다. 앱에 관리자 키를 배포하지 않고, 검증된 토큰의 사용자 정보로 접근 범위를 정한다. 공개 순위에는 참여에 동의한 사람이 허용한 항목만 포함한다.

## 4. 합성 데이터로 전환 연습

1. [대회·식품 역할](../infra/worker/README.md)과 [기록·인증 구성](../infra/records/worker/README.md)을 별도 PostgreSQL에 준비한다. 각 DB에 전용 로그인을 부여하고 Hyperdrive 쿼리 캐시는 끈다.
2. 공개 카탈로그와 C005 원본의 건수·샘플을 대조하고 검색 인덱스를 새로 만든다. 대회는 사용자 식별자, 시즌, 프로필, 제출 순서로 옮기고 참가·비공개 상태와 순위를 확인한다.
3. 기록은 인증 사용자 UUID가 먼저 복원돼야 한다. `daily_metrics` 다음에 `set_timing`을 넣고 `exchange_records`, `metric_receipts`, `exchange_receipts`까지 함께 옮긴다. 계정별 건수·버전·삭제 상태를 대조한다. 이전 전송을 다시 보내도 중복 생성되거나 더 최근 변경이 덮이지 않아야 한다. 인증 사용자 UUID가 달라졌다면 쓰기를 열지 않는다.
4. [Worker 구성](../apps/api/README.md)으로 웹과 앱을 빌드하고 계정 두 개로 교차 로그인, 재시도·충돌·복원, 식품 조회와 대회 공개 범위를 확인한다. 실제 전환 시 이전 서버와 새 서버에서 동시에 쓰기를 허용하지 않는다.
5. 이전 테이블 직접 업로드를 선택적으로 사용하던 설치가 있는지 확인한다. Worker는 Health Connect 유산소 기록을 기기에만 보관한다. 해당 원격 복제에 의존하는 설치는 전환 대상에서 제외한다.

## 5. 배포와 복구

- **PR**  [GitHub Actions](../.github/workflows/ci.yml)가 변경 범위별 테스트와 정적 미리보기 파일을 생성한다. 웹 변경 시 [Cloudflare 배포 리허설](ci_cd.md)까지 통과해야 `CI Gate`가 성공한다. PR과 일반 푸시에서는 업로드하지 않는다.
- **전환**  향후 GitHub Actions 한 곳에서만 배포를 시작한다. 통과한 커밋, 빌드 대상, 배포 ID와 DB 버전을 기록한다. 승인한 후보만 운영에 연결하고 DB 변경은 구버전과 호환되게 먼저 확장한다.
- **복구**  로그인 실패, 기록 유실·중복 또는 권한 오류가 확인되면 해당 쓰기를 중지한다. 직전 웹과 API로 트래픽을 돌리고 마지막 정상 시점 이후의 쓰기를 대조한다. 복원 후 같은 재시도 요청이 기록을 중복 생성하지 않는지 확인한다.
- **종료**  구버전 호출과 미전송 기록을 확인한 뒤 Render와 keep-warm, Vercel, 기존 인증·DB 순으로 의존성이 사라진 서비스만 종료한다. 삭제할 데이터와 폐기할 키는 별도 승인 후 처리한다.
