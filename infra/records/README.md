# 개인 기록과 로컬 테스트

개인용 앱과 웹은 이전에 계정 전송에 사용한 서울 `gains-and-guide` 프로젝트를 유지한다. 로그인 계정, 계정 사본, 기기 원본을 옮기거나 지울 필요가 없다. 식품 프로젝트 `gains-and-guide-prod`는 별도다. 저장소 루트와 이 디렉터리에서 개인 프로젝트를 기본 CLI 대상으로 연결하지 않는다.

| 구분 | 개인용 | 로컬 개발·테스트 |
|---|---|---|
| Android | 릴리스 기본값 또는 `flutter run --dart-define=RECORDS_TARGET=personal` | `flutter run` |
| 웹 (`apps/web`) | `pnpm dev:personal` 또는 `pnpm build:personal` 후 `pnpm start` | `pnpm dev` 또는 `pnpm build` 후 `pnpm start` |
| 기기 DB | 기존 `gains_v5.db`, 웹의 기존 운동·식단 IndexedDB | `gains_local_test.db`, 이름 끝에 `-test`를 붙인 IndexedDB |
| 기록 서버 | 기존 Supabase Auth와 `records.exchange_records` | 이 PC의 `127.0.0.1:55321` |
| 로그인 | 기존 계정과 설정된 소셜 로그인 | 예시 이메일과 임시 비밀번호만 사용 |

## 앱에서 웹으로 자동 동기화

개인용 앱의 **프로필 → 웹과 앱 연결**에서 로그인하고 **웹 자동 동기화**를 켠다. 처음 켤 때 **기존 기록도 함께 보내기**를 선택하면 이 기기 소유자의 과거 근력 세션과 식사, 현재 섭취 목표도 전송한다. 다른 계정에서 수동으로 가져온 항목까지 포함하므로 본인 기록만 있는 기기에서 선택한다. 기존에 보낸 항목은 ID와 내용을 대조한다. 다른 내용은 자동으로 덮어쓰지 않고 **기록 비교**에서 확인한다.

- 앱이 열려 있을 때 8초마다 SQLite 대기 목록을 확인하며 앱 복귀 시에도 재시도한다. 활성화한 기기만 해당 기록 계정의 세션을 암호화 저장한다. 앱을 종료하면 다음 실행까지 전송이 지연될 수 있다. 계정 로그아웃이나 스위치 해제로 자동 전송을 중지한다.
- 웹은 같은 계정으로 로그인한 탭에서 오늘과 선택한 날짜를 15초마다 다시 확인한다. 최근 7일과 선택 날짜 기준 7일은 처음과 약 2분마다 조회한다. 오래된 운동은 **운동 내역 → 날짜 선택**, 이전 식사는 **식단 → 날짜 선택**에서 본다.
- 자동 표시된 항목은 브라우저 메모리에만 유지한다. 브라우저의 동일 ID나 기존 목표를 우선하고 덮어쓰지 않는다. 같은 탭에서 새로고침하면 유효한 세션을 복원하고 계정 기록을 다시 조회한다. 로그아웃하면 이 탭의 세션과 자동 표시된 기록이 지워진다. 수동으로 가져온 사본과 원래 웹 기록은 남는다. 웹에서 앱으로의 전송은 수동이다.
- 삭제, 초안, 러닝 경로, 사진, 신체 측정값과 건강 원본은 전송하지 않는다. 기기 삭제가 서버 사본을 지우지 않는다. 기록 프로젝트의 기존 두 RPC만 사용한다.

## 기존 기록이 보이지 않을 때

1. 앱이나 사이트 데이터를 지우지 않는다. **프로필 → 웹과 앱 연결**에 ‘로컬 테스트용’이 보이면 개인용으로 다시 실행한다. 모드 전환에는 앱 재빌드나 웹 재시작이 필요하다. 웹 실행 환경은 빌드 때 결정된다.
2. 처음 사용했던 앱 설치나 같은 브라우저 프로필·주소·포트에서 연다. 예를 들어 `http://127.0.0.1:3000`과 `http://localhost:3000`은 저장소가 다르다.
3. 계정에서 가져올 때는 원래 로그인 방법과 계정으로 **기록 비교**를 누른다. 자동 또는 수동으로 보낸 근력 운동과 식사는 같은 날짜로 조회하고 섭취 목표는 날짜와 무관하다. 로그인으로 로컬 소유자가 바뀌지 않는다. 가져온 기기 기록은 로그아웃 뒤에도 남는다. 한 기기를 여럿이 공유하지 않는다.
4. 휴대폰에만 있던 기록, 과거 기기 백업, 이전에 별도로 가져온 근력 이력은 자동으로 계정 사본에 포함되지 않는다. 사용자 식별자가 비어 있거나 다르면 임의로 합치지 않는다.

## 로컬 통합 검증

Docker Desktop과 PowerShell을 사용한다. 저장소 루트에서 아래를 실행한다. PC의 다른 Supabase 환경과 포트를 공유하지 않는다.

```powershell
powershell.exe -NoProfile -File .\infra\records\local.ps1 start
Set-Location apps/web
pnpm.cmd build
$env:TEST_LOCAL_RECORDS='1'
$env:PLAYWRIGHT_CHANNEL='chrome'
pnpm.cmd test:e2e
```

Android 테스트 기기에서는 먼저 `adb reverse tcp:55321 tcp:55321`을 실행한다. 테스트가 끝나면 `adb reverse --remove tcp:55321`로 해당 포트만 해제한다. 실사용 기기에서 테스트하지 않는다.

- Compose는 PostgreSQL 17, Supabase Auth, PostgREST와 로컬 프록시를 실행한다. DB 포트는 호스트에 공개하지 않는다. 시작할 때 테스트용 임시 자격 증명을 만들고 `supabase/migrations`의 SQL만 순서대로 적용한다. Auth가 만든 사용자와 JWT를 사용한다. 로컬 프록시의 공개 키 대체값은 인증 권한을 부여하지 않는다.
- 로컬 이메일은 실제 메일 발송 없이 인증된다. 실명, 실제 비밀번호, 건강 기록을 넣지 않는다. 소셜 제공자, 운영 SMTP와 호스팅 정책은 이 테스트 범위 밖이다. 공개 식품 검색은 별도 경로이며 웹 통합 테스트에서는 합성 응답을 쓴다.
- 저장소 루트에서 `powershell.exe -NoProfile -File .\infra\records\local.ps1 status`로 확인한다. `stop`으로 중지하면 임시 DB에 있는 테스트 계정과 서버 사본이 사라진다. 브라우저와 앱의 테스트용 저장소는 유지된다. SQL 변경 시 이 테스트 환경만 중지 후 다시 시작한다.

### 임시 메일함을 이용한 인증 테스트

기본 로컬 서버와 별개로 외부 발송 없는 Mailpit과 인증 서버를 시작한다. 저장소 루트의 별도 PowerShell에서 실행한다. 아래 테스트는 일회용 주소마다 인증 전 로그인 차단, 수신한 링크 인증, 로그인, 동일 요청 재전송, 로그아웃과 재로그인, 계정별 기록 분리를 확인한다. 로컬 웹 빌드 후 Playwright를 실행할 때 `TEST_LOCAL_MAIL=1`을 추가하면 비밀번호 복구도 검증한다.

```powershell
$env:LOCAL_RECORDS_PORT = '55322'
$env:LOCAL_DB_PASSWORD = [guid]::NewGuid().ToString('N')
$env:LOCAL_JWT_SECRET = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
$mailStack = @('-p','gg-records-mail-test','-f','infra/records/compose.yaml','-f','infra/records/mail-test.yaml')
docker compose @mailStack up -d --wait
node infra/records/supabase/tests/mailboxes.mjs 300
# 브라우저 검증까지 마친 뒤 이 임시 환경만 종료한다.
docker compose @mailStack down
```

공개 서비스로 확대하기 전에는 개인 프로젝트의 기존 백업과 다른 서비스 권한, 가입 설정과 복귀 주소, DB 용량, 백업 복구 가능 여부를 별도로 점검한다. 로컬 검증은 클라우드의 실제 데이터나 운영 설정을 검사하지 않는다.
