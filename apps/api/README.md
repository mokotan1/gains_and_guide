# Gains & Guide API Worker

Flutter와 웹은 식품·바코드 조회, 인증 및 개인 기록을 같은 Worker로 연결할 수 있다. 식품과 기록은 별도 PostgreSQL 역할과 Hyperdrive 연결을 사용한다. 공개 미리보기에는 이 Worker를 연결하지 않는다.

| API | 동작 |
| --- | --- |
| `/v1/foods/catalog`, `/v1/foods/catalog/by-codes` | 카탈로그 검색·필터·페이지와 코드별 조회 |
| `/v1/foods/search`, `/foods/search` | MFDS 실시간 검색. 키가 없으면 503 |
| `/v1/products` | C005·외부 제품 조회와 확인된 미등록 바코드 집계 |
| `/auth/v1/*` | [허용 목록](src/identity.ts)에 있는 GoTrue 로그인, 세션, 복구 경로만 중계 |
| `/rest/v1/rpc/*` | 기록과 지표의 읽기·저장 함수 4개, 공개 카탈로그 검색 호환 경로 |
| `/v1/records/read`, `/v1/records/save` | 기존 `p_input` 계약으로 운동·식단·목표 기록을 읽고 변경 |

배포용 [진입점](src/worker.ts)은 대회 경로와 익명 토큰 발급을 제공하지 않는다. `GET /`의 `configured`는 설정 유무를 표시한다. 실제 연결은 별도로 확인한다.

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
- `npm run verify`는 타입 검사와 단위 테스트 후 배포용 번들을 로컬에서 검증한다. [대회 호환 테스트](test/pilot.ts)는 별도 [테스트 코드](src/competition-fixture.ts)를 메모리에서 빌드한다. 해당 코드와 합성 대회 DB는 배포 번들에 포함되지 않는다.
- [서버 비교 검사](test/parity.py)는 임시 DB에서 같은 데이터를 FastAPI와 Worker로 읽어 결과를 비교한다. 양방향 익명 인증과 교차 기록 읽기, 참가 취소, 순위 제외, 대표적인 400·401·404·422 응답을 확인한다. 임시 키와 DB는 실행마다 새로 만들며 운영 설정은 사용하지 않는다.
- `npm run pilot:records`는 Flutter의 실제 SQLite 대기열에서 운동·식사·목표를 로컬 Worker로 전송한다. 브라우저 검사와 같은 55331 포트를 쓰므로 순서대로 실행한다.
- [통합 테스트](test/platform.ts)는 식품·기록 DB와 가상 인증 서버를 사용한다. 실제 Worker 번들에서 계정 전환·재시도·로그아웃·제품 조회를 확인한다. [기록 테스트](test/records.test.ts)는 스냅샷을 새 DB에 복원하고 과거 전송이 이후 수정을 덮지 않는지 검사한다.
- 브라우저 테스트는 `apps/web`에서 `GG_API_ORIGIN=http://127.0.0.1:55331 pnpm build` 후 `TEST_LOCAL_RECORDS=1 TEST_WORKER=1 pnpm exec playwright test records-local.spec.ts automatic-sync.spec.ts worker-catalog.spec.ts --workers=1`을 실행한다. Playwright가 웹과 Worker를 시작한다. CI에서는 임시 Docker의 GoTrue와 PostgreSQL을 같은 경로로 연결한다.

## 환경별 연결

| 설정 | 용도 |
| --- | --- |
| `GG_API_ORIGIN` | 웹 빌드와 Flutter의 `--dart-define`에 넣을 API 원점. 생략하면 기존 서버를 유지한다. |
| `GG_RECORDS_WEB_ORIGIN` | Flutter 이메일 가입·복구 링크의 웹 원점. Worker 전환 시 `GG_WEB_ORIGIN`과 일치시킨다. |
| `GG_FOODS_DB_ID`, `GG_RECORDS_DB_ID` | [식품](../../infra/worker/README.md) 및 [개인 기록](../../infra/records/worker/README.md)의 서로 다른 Hyperdrive ID |
| `GG_WEB_ORIGIN`, `GG_RECORDS_AUTH_URL` | 웹과 인증 서버의 HTTPS 원점. 각각 Worker의 `WEB_ORIGIN`, `RECORDS_AUTH_URL`로 설정된다. 인증 원점은 Worker 자신을 가리키지 않아야 한다. |

`npm run rehearse:staging`은 마지막 두 행의 설정으로 스테이징용 번들을 만들고 업로드 없이 점검한다. 기본 `npm run verify`는 환경에 있는 운영 설정을 빌드에 넣지 않는다. 배포 토큰과 DB 비밀번호는 두 빌드 모두 필요 없다. MFDS·USDA 키는 런타임에서 별도 관리한다. 기존 공개 키 방식의 호환 경로에는 `SUPABASE_PUBLISHABLE_KEYS`를 설정한다.

웹의 일반 빌드는 루프백만 허용한다. 새 도메인은 `GG_PUBLIC_EXPORT=1 GG_API_ORIGIN=https://api.example.test pnpm run build:personal`로 검증한다. `GG_PREVIEW=1`이면 API 설정을 무시한다. Android 디버그 기기에서는 루프백 포트를 개발 PC로 연결한 뒤 테스트한다. 기록용 로컬 빌드는 외부 개인 서버에 연결하지 않는다.

## 합성 데이터 전용 스테이징

[스테이징 API](https://gains-guide-api-staging.gains-guide.workers.dev/)의 `GET /`은 설정 유무만 표시한다. DB 쿼리 성공 여부는 아래 통합 검사에서 확인한다. `identity: "synthetic"`은 가상 계정 전용이다. 소셜 로그인, 가입·복구, 외부 식품 검색, 미등록 바코드 집계는 이 환경에서 사용하지 않는다. 웹 미리보기와 실제 앱은 이 주소로 전환하지 않았다.

싱가포르의 Neon 프로젝트 `gains-guide-staging`에 PostgreSQL 17 DB 두 개가 같은 브랜치를 사용한다. 컴퓨팅 자원과 브랜치 수명은 공유한다. Hyperdrive마다 직접 연결 호스트와 전용 로그인을 사용하고 쿼리 캐시를 끈다.

| DB | 로그인 | Hyperdrive | Worker 바인딩 |
| --- | --- | --- | --- |
| `gg_foods` | `foods_worker` | `gg-foods-staging` | `FOODS_DB` |
| `gg_records` | `records_worker` | `gg-records-staging` | `RECORDS_DB` |

새 합성 환경을 준비할 때는 두 DB의 소유자를 `gg_owner`로 지정한다. 역할은 브랜치 전체에서 공유되므로 [기록 초기화](../../infra/records/worker/bootstrap.sql)를 먼저 적용한다. [기록 테스트](test/records-database.ts)와 같은 가상 사용자 두 명, claims 함수와 기록 마이그레이션을 준비한 뒤 [시험식품](test/catalog-fixture.ts)을 식품 DB에 구성한다. 로그인 비밀번호 설정 전에 [접속 제한](../../infra/worker/staging-access.sql)을 적용한다. 각 로그인으로 자신의 DB에만 접속할 수 있는지 확인한다. 이 환경의 최소 `auth.users` 테이블은 실제 인증 서버용이 아니다. 실제 로그인을 검증할 때는 [별도 인증 환경](../../infra/records/worker/README.md)을 사용한다.

### 재검증

1. `apps/api`에서 `GG_FOODS_DB_ID`와 `GG_RECORDS_DB_ID`를 위 두 설정의 ID로 지정하고 `GG_RECORDS_AUTH_URL`은 비워 둔다. 웹 패키지의 Playwright와 Chromium이 필요하다. 필요하면 `GG_CHROMIUM`에 실행 파일을 지정한다.
2. `node test/staging-live.mjs`를 실행한다. 이 명령은 일회용 서명 키를 메모리에서 만들고 공개 키만 스테이징 설정에 넣어 빌드한다. 검사가 끝나면 개인 키가 사라진다. 토큰은 6분 후 만료된다.
3. 별도 셸에서 `cf deploy --prebuilt --dry-run --no-provision`으로 대상이 `gains-guide-api-staging`인지 확인한다. 배포 승인이 있는 경우에만 4분 이내에 해당 빌드를 스테이징에 게시한다. 검사는 시험식품과 바코드를 조회하고 가상 계정 A의 목표를 저장한 뒤 재시도·충돌·계정 B 격리를 확인한다. 실행 중 다른 빌드로 출력물을 덮어쓰지 않는다.
4. DB를 연결하지 않는 점검용 빌드는 `node scripts/build.mjs --staging-locked`로 만든다. 이 빌드는 루트 상태 조회 외에는 503을 반환한다.

## 전환 범위

기존 배포본의 동작 비교와 복구를 위해 FastAPI와 기존 호스팅 진입점을 남겼다. Worker 모드에서 이전 선택형 Supabase 테이블 직접 업로드는 끈다. 운동·식단·목표는 기록 API를 거친다. Health Connect 유산소 기록은 기기에 남으며 이전 선택형 원격 복제는 지원하지 않는다.

운영 전환 전에는 [이전과 복구 절차](../../docs/cloudflare_migration.md)에 따라 별도 스테이징에서 로그인 제공자, 실제 이메일 복구, DB 권한·동시성, 기존 사용자 식별자와 기록 복원을 확인한다.
