# Worker PostgreSQL 연결

경쟁 DB는 `HYPERDRIVE`, 공개 식품 카탈로그 DB는 `FOODS_DB`로 연결한다. 각 연결에는 전용 PostgreSQL 로그인 역할을 사용한다.

## 경쟁 DB

1. 신규 DB에는 관리자로 [001_initial.sql](../../supabase/migrations/001_initial.sql)과 [006_strength_competition.sql](../../supabase/migrations/006_strength_competition.sql)을 순서대로 적용한다. 기존 DB는 현재 경쟁 테이블과 시즌 데이터를 사용한다.
2. 관리자로 `psql -v ON_ERROR_STOP=1 -f infra/worker/competition.sql`을 실행한다.
3. DB 제공자나 대화형 psql의 `\password competition_worker`에서 로그인 비밀번호를 설정한다. Hyperdrive의 `HYPERDRIVE`를 이 로그인으로 설정하고 쿼리 캐시를 끈다.

## 식품 DB

1. 신규 PostgreSQL에서 기존 카탈로그 마이그레이션이 참조하는 `anon`, `authenticated`, `service_role`, `supabase_read_only_user` 역할을 `NOLOGIN`으로 생성한다. 기존 역할이 있으면 생성 단계를 건너뛴다.
2. [마이그레이션 디렉터리](../../supabase/migrations)에서 `20261215083800_mfds_food_catalog.sql`, `20261215085100_index_mfds_search.sql`, `20261223074827_c005_barcode_catalog.sql`, `20261223075034_private_barcode_misses.sql`, `20261223081339_c005_product_details.sql`을 순서대로 적용한다. 승인된 공개 스냅샷 데이터를 식품 카탈로그, 바코드 매핑, 제품 상세 순으로 적재한 뒤 `REFRESH MATERIALIZED VIEW mfds_read.names`와 `REFRESH MATERIALIZED VIEW mfds_read.counts`를 실행한다.
3. 관리자로 `psql -v ON_ERROR_STOP=1 -f infra/worker/foods.sql`을 실행한다. DB 제공자나 대화형 psql의 `\password foods_worker`에서 비밀번호를 설정한다. Hyperdrive의 `FOODS_DB`를 이 로그인으로 설정하고 쿼리 캐시를 끈다.
4. Worker의 실시간 검색에는 `MFDS_API_KEY`를 설정한다. USDA 조회 키는 `USDA_API_KEY`로 설정할 수 있다. 호환 경로를 사용한다면 `SUPABASE_PUBLISHABLE_KEYS`에 승인된 공개 키 맵을 JSON으로 설정한다.

합성 검증 환경에서 경쟁 시즌과 프로필 조회, 테스트 기록 제출, 식품 검색과 등록 바코드 조회를 확인한다. 식품 역할은 확인된 바코드 미스 집계 함수를 호출할 수 있다. 집계 원본 열람은 관리 연결에서 확인한다.
