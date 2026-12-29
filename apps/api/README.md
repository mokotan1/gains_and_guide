# Gains & Guide API Worker

Flutter와 웹이 같은 API 주소로 대회, 식품, 인증 및 개인 기록을 사용할 수 있다. TypeScript와 Hono로 요청을 처리하고 PostgreSQL 세 곳은 각기 다른 로그인과 Hyperdrive 연결을 사용한다. 운영 서버와 앱의 기본 대상은 그대로 유지한다.

| API | 동작 |
| --- | --- |
| `POST /auth/anonymous` | 기존 익명 사용자 형식으로 발급 |
| `GET /strength/seasons/current` | 진행 중인 시즌이 없으면 `season: null` 반환 |
| `GET`, `PUT /strength/profile/me` | 별칭과 참가·공개 상태 관리. 중복 별칭은 409 |
| `POST /strength/lifts` | 세 종목의 추정 1RM과 최근 제출 제한 검사. 성공 시 201 |
| `GET /strength/records/me` | 시즌별 최고 기록과 선택한 최근 제출 내역 |
| `GET /strength/leaderboard` | 참가와 공개에 동의하고 세 종목을 완료한 사용자만 집계 |
| `GET /strength/rank/me` | 본인 순위 또는 제외 사유와 전체 참가자 수 |
| `/competition/*` | 구버전 앱의 시즌·프로필·참가·공개·제출·통계·순위 8개 경로 |
| `/v1/foods/catalog`, `/v1/foods/catalog/by-codes` | 카탈로그 검색·필터·페이지와 코드별 조회 |
| `/v1/foods/search`, `/foods/search` | MFDS 실시간 검색. 키가 없으면 503 |
| `/v1/products` | C005·외부 제품 조회와 확인된 미등록 바코드 집계 |
| `/auth/v1/*` | [허용 목록](src/identity.ts)에 있는 GoTrue 로그인, 세션, 복구 경로만 중계 |
| `/rest/v1/rpc/*` | 기록과 지표의 읽기·저장 함수 4개, 공개 카탈로그 검색 호환 경로 |
| `/v1/records/read`, `/v1/records/save` | 기존 `p_input` 계약으로 운동·식단·목표 기록을 읽고 변경 |

FastAPI와 같이 합계가 같으면 별칭 오름차순으로 순위를 매긴다. 같은 종목의 동일한 제출도 하루 3회까지는 별건으로 처리한다. Worker는 한 사용자의 제한 검사와 쓰기를 한 트랜잭션에 넣고 프로필 행을 잠근다. 참가 취소 시 Flutter가 두 플래그를 동시에 끄는 요청을 양쪽 서버 모두 허용한다.

## 로컬에서 재현하기

저장소 루트에서 Flutter 3.38.5, Node.js 24, Python 3.11 가상 환경으로 실행한다. Windows에서 `dart`가 배치 파일이면 `DART_BIN`을 Flutter SDK의 `bin/cache/dart-sdk/bin/dart.exe` 절대 경로로 지정한다. Python 가상 환경을 활성화하지 않았다면 `PYTHON_BIN`에 인터프리터 경로를 지정한다.

```sh
flutter pub get --enforce-lockfile
flutter test --no-pub test/features/big3_competition
python -m pip install -r backend_ai/requirements-test.txt -c backend_ai/requirements.lock
cd apps/api
npm ci --ignore-scripts --no-audit --no-fund
npm run verify
```

[이관 워크플로](../../.github/workflows/strength-pilot.yml)는 단독으로 실행하거나 기존 CI에서 호출한다. [변경 경로](../../.github/ci/check.py)에 따라 API 이관 검사가 선택되면 CI Gate는 이 검사가 성공해야 통과한다.

- [Flutter 위젯 테스트](../../test/features/big3_competition/strength_play_test.dart)는 390×844 화면에서 가상 저장소를 사용해 참가, 기록 입력, 순위, 비공개, 참가 취소를 검증한다.
- `npm run verify`는 타입 검사와 단위 테스트 후 Worker 번들을 만들어 업로드 없이 검사한다. [플레이 테스트](test/pilot.ts)는 같은 번들을 로컬 workerd에서 실행한다. PGlite에 기존 001·006 SQL을 적용하고 가상 시즌을 만든다. [실제 앱의 Dart 클라이언트](test/flutter_pilot.dart)로 두 계정의 요청을 보내고 계정 분리와 기록 보존을 확인한다.
- [서버 비교 검사](test/parity.py)는 임시 DB에서 같은 데이터를 FastAPI와 Worker로 읽어 결과를 비교한다. 양방향 익명 인증과 교차 기록 읽기, 참가 취소, 순위 제외, 대표적인 400·401·404·422 응답을 확인한다. 임시 키와 DB는 실행마다 새로 만들며 운영 설정은 사용하지 않는다.
- `npm run pilot:records`는 Flutter의 실제 SQLite 대기열에서 운동·식사·목표를 로컬 Worker로 전송한다. 브라우저 검사와 같은 55331 포트를 쓰므로 순서대로 실행한다.
- [통합 테스트](test/platform.ts)는 식품·기록 DB와 가상 인증 서버를 사용한다. 실제 Worker 번들에서 계정 전환·재시도·로그아웃·제품 조회를 확인한다. [기록 테스트](test/records.test.ts)는 스냅샷을 새 DB에 복원하고 과거 전송이 이후 수정을 덮지 않는지 검사한다.
- 브라우저 테스트는 `apps/web`에서 `GG_API_ORIGIN=http://127.0.0.1:55331 pnpm build` 후 `TEST_LOCAL_RECORDS=1 TEST_WORKER=1 pnpm exec playwright test records-local.spec.ts automatic-sync.spec.ts worker-catalog.spec.ts --workers=1`을 실행한다. Playwright가 웹과 Worker를 시작한다. CI에서는 임시 Docker의 GoTrue와 PostgreSQL을 같은 경로로 연결한다.

## 환경별 연결

| 설정 | 용도 |
| --- | --- |
| `GG_API_ORIGIN` | 웹 빌드와 Flutter의 `--dart-define`에 넣을 API 원점. 생략하면 기존 서버를 유지한다. |
| `GG_RECORDS_WEB_ORIGIN` | Flutter 이메일 가입·복구 링크의 웹 원점. Worker 전환 시 `GG_WEB_ORIGIN`과 일치시킨다. |
| `GG_HYPERDRIVE_ID`, `GG_FOODS_DB_ID`, `GG_RECORDS_DB_ID` | [대회·식품](../../infra/worker/README.md) 및 [개인 기록](../../infra/records/worker/README.md)의 서로 다른 Hyperdrive ID |
| `GG_WEB_ORIGIN`, `GG_RECORDS_AUTH_URL` | 웹과 인증 서버의 HTTPS 원점. 각각 Worker의 `WEB_ORIGIN`, `RECORDS_AUTH_URL`로 설정된다. 인증 원점은 Worker 자신을 가리키지 않아야 한다. |

`npm run rehearse:staging`은 마지막 두 행의 설정으로 스테이징용 번들을 만들고 업로드 없이 점검한다. 기본 `npm run verify`는 환경에 있는 운영 설정을 빌드에 넣지 않는다. 배포 토큰과 DB 비밀번호는 두 빌드 모두 필요 없다. 실제 연결 시 익명 대회 계정의 연속성을 위한 `AUTH_JWT_SECRET`과 MFDS·USDA 키는 런타임에서 별도 관리한다. 기록 인증과 대회 서명 키를 공유하지 않는다. 기존 공개 키 방식의 호환 경로에는 `SUPABASE_PUBLISHABLE_KEYS`를 설정한다.

웹의 일반 빌드는 루프백만 허용한다. 새 도메인은 `GG_PUBLIC_EXPORT=1 GG_API_ORIGIN=https://api.example.test pnpm run build:personal`로 검증한다. `GG_PREVIEW=1`이면 API 설정을 무시한다. Android 디버그 기기에서는 루프백 포트를 개발 PC로 연결한 뒤 테스트한다. 기록용 로컬 빌드는 외부 개인 서버에 연결하지 않는다.

## 전환 범위

기존 배포본의 동작 비교와 복구를 위해 FastAPI와 기존 호스팅 진입점을 남겼다. Worker 모드에서 이전 선택형 Supabase 테이블 직접 업로드는 끈다. 운동·식단·목표는 기록 API를 거친다. Health Connect 유산소 기록은 기기에 남으며 이전 선택형 원격 복제는 지원하지 않는다.

운영 전환 전에는 [이전과 복구 절차](../../docs/cloudflare_migration.md)에 따라 별도 스테이징에서 로그인 제공자, 실제 이메일 복구, DB 권한·동시성, 기존 사용자 식별자와 기록 복원을 확인한다.
