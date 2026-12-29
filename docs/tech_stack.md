# Gains & Guide 기술 스택

[로컬 테스트·기본 설정·이관 목표·관리자 구조도](tech_stack.html) · 파일을 브라우저로 열면 환경별 연결 경로를 전환할 수 있습니다.

`migration/strength-worker`의 코드와 설정을 기준으로 정리했습니다. 공개 호스트의 현재 배포 상태는 확인 범위에 포함하지 않았습니다.

## 관리자 접속 경로

[로컬 실행 스크립트](../apps/admin/start-local.ps1)를 실행하고 임시 비밀번호를 직접 입력한 뒤 별도 비공개 창에서 `http://127.0.0.1:4173/`을 엽니다. 로그인 이름은 `admin`입니다. 일반 웹의 이메일 계정과 관리자는 다른 인증을 사용합니다.

```mermaid
flowchart LR
    Local[로컬 관리자] -->|Basic 인증| Demo[127.0.0.1 · 4173]
    Demo --> Fixture[(관리자 전용 PGlite 합성 데이터)]
    Admin[운영 관리자] -.-> Access[Cloudflare Access]
    Access -.-> AdminWorker[독립 관리자 Worker]
    AdminWorker -.-> Store[ADMIN_STORE 구현 필요]
    Store -.-> Projection[(계정·활동 최소 집계)]
    Store -.-> Audit[(영구 감사 로그)]
```

점선은 운영 연결에 필요한 경로입니다. 웹에서 가입한 사용자를 운영 콘솔에서 조회하려면 [관리자 데이터 계약](../apps/admin/contract.ts)을 구현하고 [집계 기준](../apps/admin/data/README.md)에 따라 관리자용 조회 데이터를 만들어야 합니다. 개인 운동·식단 원문을 콘솔로 복제하지 않습니다. 정지·삭제 작업은 별도 권한과 감사 기록을 갖춘 서버를 통해 처리해야 합니다.

## 앱과 웹

| 실행 환경 | 기술과 역할 | 저장 위치 |
| --- | --- | --- |
| Android | Flutter·Dart, Riverpod. 운동·러닝·식단·리포트, 네이티브 카메라와 Health Connect 연동. [앱 진입점](../lib/main.dart) · [Android 코드](../android/app/src/main/) · [의존성](../pubspec.yaml) | sqflite 기반 SQLite에 기록과 전송 대기열을 저장. 앱 번들에는 오프라인 식품 카탈로그를 포함하고, 자동 동기화를 켠 경우 로그인 세션은 보안 저장소에 보관. [동기화 안내](../infra/records/README.md) |
| 웹 | Next.js App Router·React·TypeScript·Tailwind CSS. Zustand로 화면 상태를 관리하며 공개 배포용 빌드는 정적 `out/`을 생성. [웹 구성](../apps/web/README.md) · [의존성](../apps/web/package.json) | Dexie와 IndexedDB에 출처별 운동 초안·로컬 내역·식단 등을 저장. 로그인 세션은 탭의 `sessionStorage`에 저장. [운동 저장소](../apps/web/src/lib/store.ts) |

## 기본 서버와 이관 구조

| 기능 | API 주소를 지정하지 않은 기본 경로 | 이관 구현 |
| --- | --- | --- |
| 웹 제공 | Vercel의 정적 웹. [공개 웹 빌드](../apps/web/README.md) | Cloudflare Workers Static Assets 리허설과 선택적 미리보기 게시 설정. [CI/CD](ci_cd.md) |
| 대회 | Render 배포 설정의 Python·FastAPI와 PostgreSQL. 익명 인증, 시즌, 3대 기록·순위, 대체 식품 검색. [Render 설정](../render.yaml) · [FastAPI 진입점](../backend_ai/main.py) | Hono Worker의 `/strength` 및 구버전 `/competition` 호환 경로. [Worker API](../apps/api/README.md) |
| 식품·바코드 | 서울 리전 Supabase 식품 프로젝트의 Edge Functions·PostgreSQL. [식품 함수](../supabase/functions/) · [DB 자료](launch_database.md) | Worker에서 카탈로그·바코드·MFDS 조회를 제공하고 식품 전용 PostgreSQL에 연결. [식품과 대회 DB 권한](../infra/worker/README.md) |
| 계정·개인 기록 | 별도 Supabase 프로젝트의 Auth·PostgreSQL RPC. [개인 기록](../infra/records/README.md) | Worker가 GoTrue의 허용된 인증 요청을 중계하고 기록 전용 PostgreSQL에 연결. [기록 전송 계약](../shared/api-contracts/record-exchange-v1.md) · [인증과 기록 DB](../infra/records/worker/README.md) |

Flutter와 웹은 빌드 설정 `GG_API_ORIGIN`으로 통합 API를 선택합니다. 운영 전환 계획에서는 웹 정적 파일과 통합 API를 각각 별도 Cloudflare 호스트로 제공합니다. Hyperdrive는 PostgreSQL 연결을 관리하며 대회·식품·기록마다 별도 바인딩과 DB 역할을 사용합니다. [Cloudflare 이관 계획](cloudflare_migration.md)

```mermaid
flowchart LR
    Web[브라우저] --> Static[Cloudflare 정적 웹]
    Web --> Indexed[(IndexedDB)]
    Android[Flutter Android] --> SQLite[(SQLite)]
    Web --> API[TypeScript · Hono API Worker]
    Android --> API
    API --> Auth[외부 GoTrue 인증 원점]
    API --> HD[Hyperdrive · 기능별 바인딩 3개]
    HD --> Competition[(대회 PostgreSQL)]
    HD --> Food[(식품 PostgreSQL)]
    HD --> Records[(기록 PostgreSQL)]
```

## 로컬 검증과 배포 보호

- **이번 웹 로컬 환경**은 `127.0.0.1:3217`에서 웹 빌드를 열고 `GG_API_ORIGIN=http://127.0.0.1:55331`로 Miniflare의 Worker를 호출합니다. 인증과 기록은 임시 Docker GoTrue·PostgreSQL, 식품은 합성 PGlite 데이터를 사용합니다. 외부 요청을 차단했고 이 실행에는 대회 DB가 없습니다. 대회는 별도의 Worker 플레이 테스트에서 합성 시즌으로 검사합니다. [Worker 재현 절차](../apps/api/README.md)
- **기록 보호**는 검증된 계정 식별자로 접근 범위를 정하고 운동·식사·섭취 목표만 교환합니다. 운동 초안, 사진, 러닝 경로, 건강 원본은 기기에 둡니다. 이관 리허설에서는 계정 전환, 재시도 중복, 충돌, 백업 복원을 검사합니다. [기록 안내](../infra/records/README.md) · [이관 검증](cloudflare_migration.md#4-합성-데이터로-전환-연습)
- **운영 콘솔**은 독립 TypeScript Worker와 정적 UI로 구성됩니다. 로컬 데모는 합성 데이터를 사용합니다. 운영 진입점은 Cloudflare Access 토큰과 관리자 이메일을 검증하며 인증 설정이나 데이터 저장소가 비어 있으면 화면과 API를 닫습니다. 운영 데이터 연결과 영구 감사 로그는 준비 단계입니다. [관리자 구성](../apps/admin/README.md)
- **GitHub Actions**는 변경 경로에 따라 Flutter·웹·관리자·Python·Worker 검사를 선택합니다. 웹은 ESLint·TypeScript·Vitest·Playwright와 정적 빌드를 검사합니다. main 대상 PR과 main 푸시에서 웹 검사가 선택되면 정적 산출물과 Cloudflare 리허설까지 실행합니다. 게시 허용 조건을 충족한 수동 실행에서만 별도 미리보기 Worker를 갱신할 수 있습니다. [CI 워크플로](../.github/workflows/ci.yml) · [이관 테스트](../.github/workflows/strength-pilot.yml) · [게시 조건](ci_cd.md)
