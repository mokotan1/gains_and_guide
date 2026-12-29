# 시즌 3대 대회 API 이관

Flutter가 사용하는 대회 요청을 TypeScript, Hono, Cloudflare Workers와 PostgreSQL로 옮긴 첫 단계다. 기존 FastAPI와 같은 `user_profiles`, `strength_*` 테이블을 사용한다. 앱의 기본 서버 주소와 운영 데이터는 변경하지 않는다.

| API | 동작 |
| --- | --- |
| `POST /auth/anonymous` | 기존 익명 사용자 형식으로 발급 |
| `GET /strength/seasons/current` | 진행 중인 시즌이 없으면 `season: null` 반환 |
| `GET`, `PUT /strength/profile/me` | 별칭과 참가·공개 상태 관리. 중복 별칭은 409 |
| `POST /strength/lifts` | 세 종목의 추정 1RM과 최근 제출 제한 검사. 성공 시 201 |
| `GET /strength/records/me` | 시즌별 최고 기록과 선택한 최근 제출 내역 |
| `GET /strength/leaderboard` | 참가와 공개에 동의하고 세 종목을 완료한 사용자만 집계 |
| `GET /strength/rank/me` | 본인 순위 또는 제외 사유와 전체 참가자 수 |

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

[이관 워크플로](../../.github/workflows/strength-pilot.yml)는 단독으로 실행하거나 기존 CI에서 호출한다. [변경 경로](../../.github/ci/check.py)에 따라 대회 검사가 선택되면 CI Gate는 이 검사가 성공해야 통과한다.

- [Flutter 위젯 테스트](../../test/features/big3_competition/strength_play_test.dart)는 390×844 화면에서 가상 저장소를 사용해 참가, 기록 입력, 순위, 비공개, 참가 취소를 검증한다.
- `npm run verify`는 타입 검사와 단위 테스트 후 Worker 번들을 만들어 업로드 없이 검사한다. [플레이 테스트](test/pilot.ts)는 같은 번들을 로컬 workerd에서 실행한다. PGlite에 기존 001·006 SQL을 적용하고 가상 시즌을 만든다. [실제 앱의 Dart 클라이언트](test/flutter_pilot.dart)로 두 계정의 요청을 보내고 계정 분리와 기록 보존을 확인한다.
- [서버 비교 검사](test/parity.py)는 임시 DB에서 같은 데이터를 FastAPI와 Worker로 읽어 결과를 비교한다. 양방향 익명 인증과 교차 기록 읽기, 참가 취소, 순위 제외, 대표적인 400·401·404·422 응답을 확인한다. 임시 키와 DB는 실행마다 새로 만들며 운영 설정은 사용하지 않는다.

## 전환 전 남은 확인

현재 빌드에는 배포용 바인딩이나 도메인이 없다. `HYPERDRIVE`와 인증 설정이 없으면 보호 경로를 열지 않는다. 기존 익명 사용자 복원에는 같은 서명 설정이 필요하다. Supabase 로그인은 발급자, 대상, 서명과 만료 시각을 확인한다. 만료가 없는 토큰은 Worker에서 거부한다.

실제 전환 전 별도 스테이징 PostgreSQL에서 역할·권한, 동시 제출, 시간대와 연결 제한을 확인한다. 기존 FastAPI와 Worker가 같은 사용자에 대해 동시에 기록을 쓰지 않게 한다. 이전 버전의 `/competition`과 `/foods/search`는 FastAPI에 남아 있으므로 전체 호스트를 일괄 교체하지 않는다. [전환 및 복구 절차](../../docs/cloudflare_migration.md)를 따른다.
