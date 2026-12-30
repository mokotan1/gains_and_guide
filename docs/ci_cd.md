# CI와 Cloudflare 웹 미리보기

[API 이관 워크플로](../.github/workflows/strength-pilot.yml)는 식품·인증·기록을 검사한다. 대회 호환성은 별도 로컬 테스트에서만 확인한다. 기존 CI의 `strength` 작업 이름은 유지한다. 배포 권한 없이 로컬 Worker와 가상 DB의 계약 및 복원, 합성 ID로 식품·기록 Hyperdrive 바인딩 두 개, 임시 GoTrue와 PostgreSQL을 통한 브라우저 동기화, 모의 소셜 로그인을 검사한다. 수동 실행도 실제 배포를 수행하지 않는다.


[워크플로](../.github/workflows/ci.yml)는 운영 서비스를 바꾸지 않는다. 기존 `91c2869`에서 웹 미리보기 파일을 GitHub에 보관하던 단계에 Cloudflare 리허설과 선택적 수동 게시를 추가했다.

| 실행 | 검사 범위 | 외부 게시 |
| --- | --- | --- |
| main을 대상으로 한 PR, main 푸시 | [변경 경로](../.github/ci/check.py)에 따라 Android·웹·관리자·Python API·데이터·[API Worker](../apps/api/README.md) 검사 선택 | 없음 |
| Actions에서 CI 수동 실행 | 모든 검사와 리허설 | 기본값 꺼짐 |
| 조건을 모두 충족한 수동 게시 | 같은 실행의 웹 산출물 재확인 | 별도 Worker 한 곳만 갱신 |

## CI Gate와 리허설

1. 저장소 검사, 워크플로 검사, 비밀정보 유출 검사와 의존성 감사를 실행한다. [관리자 검사](../apps/admin/README.md)는 운영 데이터 없이 타입, 권한, 데이터 처리와 브라우저 동작을 검증한다.
2. 웹 검사가 선택되면 `GG_PUBLIC_EXPORT=1 GG_PREVIEW=1`로 빌드한다. [검증기](../.github/deploy/verify.py)가 파일 경로와 내용, 빈 식품 API 설정을 확인하고 파일별 SHA-256을 모아 전체 해시를 만든다. GitHub의 `web-preview` 보관 기간은 3일이다.
3. `Cloudflare dry run`은 동일 실행의 산출물 ID로 파일을 받는다. [준비 스크립트](../.github/deploy/prepare.sh)가 해시를 대조하고 고정한 [cf CLI](../.github/deploy/package.json)로 업로드 없이 정적 파일을 준비한다. 생성된 Worker 이름과 파일 구성을 검사하고 해시를 다시 대조한다. Cloudflare 인증 정보가 필요 없다.
4. `CI Gate`는 선택된 검사가 빠지거나 실패하면 실패한다. 웹 검사가 선택되면 리허설도 필수다. 실제 업로드는 이 판정 이후의 별도 작업이다.

## 미리보기 게시를 허용하기 전

게시 대상은 `gains-guide-web-preview`라는 고정 Worker다. 새 버전이 이 Worker의 전체 트래픽을 받는다. 주소가 공개될 수 있으므로 개인용 웹, 운영 API, 관리자 앱, 운영 도메인을 연결하지 않는다.

- 2026-12-30에 [공개 미리보기](https://gains-guide-web-preview.gains-guide.workers.dev/)를 생성했다. [CI 실행 52460001698](https://github.com/mokotan1/gains_and_guide/actions/runs/52460001698)의 정적 파일 29개를 사용했다. 생성 권한을 CI에 부여하지 않는다.
- 이후 [Cloudflare Account API tokens](https://developers.cloudflare.com/fundamentals/api/get-started/account-owned-tokens/)에서 해당 계정의 **Specified Workers → gains-guide-web-preview → Editor**로 제한한다. [Workers 권한표](https://developers.cloudflare.com/workers/authorization/workers/)에 따르면 기존 Worker 버전 갱신에는 Editor가 필요하다. 계정 전체 Workers 편집, DNS, Routes, Pages, DB 권한은 부여하지 않는다.
- [만료 기간](https://developers.cloudflare.com/fundamentals/api/how-to/restrict-tokens/)은 발급 시 지정한다. 기본은 무기한이다. 파일럿은 30일 후 만료와 사전 교체를 권장한다. 워크플로에서 토큰을 발급하거나 갱신하지 않는다.

| GitHub 위치 (`mokotan1/gains_and_guide`) | 이름 | 용도 |
| --- | --- | --- |
| Environment `cloudflare-preview` → Secrets | `CLOUDFLARE_API_TOKEN` | 최종 업로드 단계에서만 사용 |
| 같은 Environment → Variables | `CLOUDFLARE_ACCOUNT_ID` | 해당 Worker가 속한 Cloudflare 계정 ID |
| 저장소 Actions → Variables | `CF_PREVIEW_ENABLED` | 문자열 `true`일 때만 수동 게시 허용 |

환경의 배포 브랜치를 `main`으로 제한한다. 별도 승인자가 필요하면 환경에서 Required reviewers 규칙을 설정한다. 환경 이름만 지정해도 승인이 강제되지는 않는다.

## 실제 실행 조건

워크플로가 기본 브랜치에 병합된 후 원본 저장소에서 `main`을 선택해 `workflow_dispatch`로 실행한다. `publish_preview`를 켜고 저장소 허용 변수도 켜져 있어야 한다. `CI Gate`와 리허설 통과 후 환경 보호 규칙을 적용한다. 산출물을 다시 검증하고 현재 `main`의 SHA와 일치하며 두 환경 설정이 모두 있을 때만 `cf deploy --prebuilt --no-provision`을 실행한다.

게시를 중단하려면 허용 변수를 끄고 대기·진행 중인 게시 작업을 취소한다. 이미 올라간 버전은 자동 복원되지 않는다. 필요하면 해당 Worker에서 검증한 이전 버전으로 되돌린다. 운영 전환은 [이전 계획](cloudflare_migration.md)에서 별도로 관리한다.
