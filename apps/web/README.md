# Gains & Guide 웹

기존 Flutter 저장소의 독립 Next.js 앱이다. 루트에서 Flutter나 Python을 실행하지 않아도 된다. 현재는 개인 서버나 API 키 없이 운동 기록을 시험할 수 있다. [서비스 설계와 출시 계획](../../docs/web_pilot.md)은 별도 문서에서 관리한다.

## 로컬 실행

이 저장소에서 Node.js 24.13.1과 pnpm 11.25.0으로 검증했다. PowerShell에서 저장소 루트 기준으로 실행한다.

```powershell
Set-Location apps/web
pnpm.cmd install --frozen-lockfile
pnpm.cmd dev
```

브라우저에서 [로컬 운동 기록](http://127.0.0.1:3000)을 연다. 개발 서버는 루프백에서만 수신한다. macOS와 Linux에서는 `pnpm.cmd` 대신 `pnpm`을 사용한다.

- 운동명이나 **운동 추가**를 누르면 한글·영문 검색이 열린다. 기본 운동은 백 스쿼트 3세트다.
- 중량과 횟수를 입력한 뒤 체크하면 운동 요약에 반영된다. 맨몸 운동은 0kg을 입력한다. **운동 저장**은 완료한 세트만 운동 내역으로 옮긴다.
- 초안과 내역은 같은 브라우저 프로필의 같은 출처(호스트와 포트)에 있는 IndexedDB에 남는다. 다른 탭에서 이미 바뀐 초안은 덮어쓰지 않는다. 사이트 데이터를 지우면 기록이 사라진다. 공용 기기에서는 실제 개인 기록을 입력하지 않는다.
- 휴식 타이머의 **직접 입력**에서 분과 초를 입력한다. 빈칸은 0으로 처리하며 1초부터 99분 59초까지 설정할 수 있다. 실행 중에는 편집하는 동안 멈추고 적용하면 새 시간으로, 취소하면 남은 시간부터 계속된다. 새로고침하면 마지막 설정 시간으로 초기화된다.

## 검증

```powershell
pnpm.cmd check
pnpm.cmd build
pnpm.cmd exec playwright install chromium
pnpm.cmd test:e2e
```

- `check`는 ESLint, TypeScript, Vitest를 실행한다. `build`는 배포용 Next.js 빌드를 생성한다.
- E2E는 빌드한 앱을 127.0.0.1의 3217 포트에서 실행한다. 설치된 Chrome을 쓰려면 Chromium 설치를 건너뛰고 PowerShell에서 `$env:PLAYWRIGHT_CHANNEL='chrome'`을 설정한 뒤 테스트한다.
- 개발 및 빌드 시 [공개 자산 준비 스크립트](scripts/prepare-assets.mjs)가 저장소의 운동 목록, 한글 이름 매핑과 대표 사진을 읽는다. `public/generated`는 생성 결과다. 원본을 바꾼 경우 `pnpm.cmd catalog`로 다시 생성할 수 있다.
- 배포 패키지를 별도로 만들 때에는 저장소 루트가 있는 CI에서 자산 생성을 먼저 마친 후 웹 디렉터리에서 `pnpm exec next build`를 실행한다. DB 파일, 백업 또는 운영 비밀 키를 공개 폴더에 복사하지 않는다.

## 코드 위치

| 경로 | 역할 |
| --- | --- |
| `src/app` | Next.js App Router, 페이지, 테마 |
| `src/components` | 운동 입력, 검색, 휴식 타이머, shadcn/ui 방식의 공통 버튼 |
| `src/lib/workout.ts` | 운동·세트 타입과 입력 검증, 운동량 계산 |
| `src/lib/store.ts` | Zustand 편집 상태, Dexie 트랜잭션, 로컬 초안과 내역 |
| `e2e` | Playwright 브라우저 테스트 |

웹의 로그인·DB 연동은 후속 단계다. 기존 식품 검색 서버에 사용자 기록을 쓰지 않는다. 세션 ID와 세트 키는 UUID를 사용하며, 연동 시 API의 `session_id`와 `set_id`로 각각 매핑한다.
