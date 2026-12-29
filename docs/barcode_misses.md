# 미등록 식품 바코드 보고

서울 운영 프로젝트 `hbblyyqewpajplfcnrmw`의 비공개 스키마 `barcode_misses`에 집계한다. 사용자 식단과 식약처 카탈로그에는 기록하지 않는다. [마이그레이션](../supabase/migrations/20261223075034_private_barcode_misses.sql)은 2026-12-23 운영 DB에 적용했다.

## 집계 조건

1. 기기에 저장된 제품이 없거나 사용자가 재조회를 요청하면 앱과 웹에서 `products` 함수에 `code`, `platform`(app/web), `input_method`(scan/manual)를 전달한다. 웹에서 사진으로 읽은 번호를 그대로 조회하면 scan, 직접 입력하거나 사진 인식 결과를 수정하면 manual로 분류한다. 사진은 서버에 보내지 않는다. 방식이 없는 구버전 요청은 제품을 조회할 수 있지만 집계에서 제외한다.
2. 서버가 GTIN 길이와 검사 숫자를 검증한다. 국내 C005 매핑, Open Food Facts, USDA 조회에서 미발견이 확인된 `not_found`만 집계한다. 정상 제품, 후보 충돌, 영양정보 부족, 잘못된 형식, API 장애, 응답 누락과 호출 제한은 미등록에 포함하지 않는다.
3. [서버 함수](../supabase/functions/products/index.ts)는 서버 전용 키로 `public.record_barcode_miss`를 호출한다. 익명·로그인 앱 역할의 실행 권한을 회수했다. 이 함수는 호출자 권한으로 비공개 함수에 세 값만 전달한다. DB에서도 코드와 입력값을 재검증한다.
4. 저장 열은 한국 날짜, 왼쪽을 0으로 채운 14자리 GTIN 문자열, 플랫폼, 입력 방식, 건수다. 계정, IP, 개인 식단, 사진, OCR, 요청 원문, 개별 시각은 이 표에 저장하지 않는다. 조회 성공 후 등록한 영양표는 사용자 기기에 남는다.

건수는 사용자 수가 아니다. 같은 번호에 대한 명시적 요청이 여러 건이면 조회 캐시를 사용해도 각각 센다. 서버 인스턴스당 1분에 새 조회 15건, 미등록 기록 시도 60건까지 허용한다. 기록 장애 시 자동 재시도 없이 조회 결과를 돌려주므로 누락될 수 있다. 번호는 서버가 검증하지만 플랫폼과 입력 방식은 클라이언트가 제공한다.

## 소유자 보고

매일 한국 시간 오전 9시에 이 기기의 Codex가 [전날 보고](../infra/barcode-misses/daily.sql)를 실행한다. 미등록이 있으면 총건수, 고유 번호 수, 앱·웹별 건수, 스캔·직접입력별 건수, 전날 상위 10개와 직전 30일 누적을 이 대화에 보고한다. 플랫폼과 입력 방식은 동일한 요청을 나눠 본 두 가지 기준이다. 접속 실패는 0건으로 간주하지 않는다.

로컬 예약은 해당 기기에서 실행된다. 서울 프로젝트에 접근 가능한 CLI가 필요하다. 수동 검산은 저장소 루트에서 Supabase CLI 3.6 기준으로 다음 명령을 사용한다. [전체 보고](../infra/barcode-misses/report.sql)는 오늘을 포함한 30일이다.

```powershell
supabase db query --remote=hbblyyqewpajplfcnrmw --read-only --file infra/barcode-misses/daily.sql
supabase db query --remote=hbblyyqewpajplfcnrmw --read-only --file infra/barcode-misses/report.sql
```

## 운영 검증

- [DB 테스트](../infra/barcode-misses/tests/verify.mjs)는 [개인 기록 테스트](record_metrics.md)와 같은 PGlite 의존성을 사용한다. `node infra/barcode-misses/tests/verify.mjs`로 공개 역할 접근 거부, 키와 검사 숫자, 원자적 합산, 한국 날짜 경계, 보고 결과를 검증한다.
- `node --test supabase/functions/products/*.test.mjs`로 정상 제품, 후보 충돌, 정보 부족, 외부 장애, 중복 조회와 집계 실패 시 동작을 검증한다.
- 운영 서버에서 합성 바코드로 앱 스캔·앱 직접 입력·웹 직접 입력 각 1건이 합산되는지 확인했다. 정상 제품, 중복 후보와 영양 부족 제품은 0건이었다. 검증용 세 행은 확인 후 정리했다.
- 일반 가동 점검은 `code`만 넘겨 통계에 포함하지 않는다. 집계 표 및 보고 뷰를 REST 공개 스키마에 추가하지 않는다.
