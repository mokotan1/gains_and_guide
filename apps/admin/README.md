# Gains & Guide 운영 콘솔

일반 웹과 별도로 실행하는 관리자 앱입니다. 데모는 [합성 데이터](data/README.md)만 사용합니다. 계정 삭제는 데모 상태만 바꾸고, 공지를 공개해도 사용자 앱에는 전송되지 않습니다. 서버를 재시작하면 변경 내용과 처리 기록이 초기화됩니다.

## 로컬에서 열기

Node.js 24와 pnpm 11.25.0으로 저장소 루트에서 실행합니다. PowerShell에서 이번 데모에만 사용할 공백 없는 영문·숫자·기호 24~128자를 입력합니다.

```powershell
Set-Location apps/admin
pnpm install --frozen-lockfile
$password = Read-Host 'Temporary demo password' -AsSecureString
try {
  $env:ADMIN_DEMO_PASSWORD = [System.Net.NetworkCredential]::new('', $password).Password
  node --import tsx src/local.ts
} finally {
  Remove-Item Env:ADMIN_DEMO_PASSWORD -ErrorAction SilentlyContinue
  $password.Dispose()
}
```

새 브라우저 비공개 창에서 [로컬 콘솔](http://127.0.0.1:4173/)을 열고 사용자 이름 `admin`과 방금 입력한 비밀번호를 사용합니다. 종료할 때 창을 닫고 서버를 Ctrl+C로 정지합니다. 포트는 `ADMIN_DEMO_PORT`로 바꿀 수 있습니다.

## 확인할 수 있는 기능

- 대시보드에서 오늘 활동 사용자와 식단·운동 기록, 가입 현황, D1·D7 재방문율, 최근 7일 추이를 봅니다.
- 별칭이나 ID로 사용자를 찾아 상세 내역을 보고 정지·해제·삭제를 시험합니다. 삭제 요청은 해당 계정 삭제와 함께 처리됩니다.
- 요청함에서 문의를 처리하고, 식품 DB와 오류 모니터링에서 최근 24시간의 검색 실패와 API 오류를 확인합니다.
- 공지를 작성·수정하고 공개 여부를 바꾼 뒤 처리 기록에서 담당자와 작업을 확인합니다.

## 테스트

```sh
pnpm typecheck
pnpm test
pnpm exec playwright install chromium
node e2e/pilot.mjs
```

브라우저 검사는 임시 서버와 독립 브라우저를 띄우고 외부 요청을 차단합니다. 기존 Chromium을 쓰려면 `PLAYWRIGHT_EXECUTABLE_PATH`에 실행 파일 경로를 지정합니다.

## 운영 연결 전

[Worker 진입점](src/worker.ts)은 Cloudflare Access 서명, 발급자, 대상, 만료, 허용 이메일을 검사합니다. `ADMIN_ORIGIN`은 관리 화면의 HTTPS 원본 주소, `ACCESS_TEAM_DOMAIN`은 `https://<team>.cloudflareaccess.com`, `ACCESS_AUDIENCE`는 앱 대상 값, `ADMIN_EMAILS`는 쉼표로 나눈 허용 목록입니다. 인증 설정이나 `ADMIN_STORE` 구현이 없으면 화면과 API를 열지 않습니다.

향후 전용 호스트에 Access 정책을 적용하고 `ASSETS`에 `ui/`만 연결합니다. 정적 파일도 Worker 인증을 먼저 거치도록 `assets.run_worker_first = true`가 필요합니다. 운영용 데이터 접근 계층과 영구 감사 로그는 아직 연결하지 않았습니다. [웹 미리보기 워크플로](../../docs/ci_cd.md)는 관리자 앱을 배포하지 않습니다.
