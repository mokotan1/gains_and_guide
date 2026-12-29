# 첫 출시의 서버와 계정

2026-12-17 · Android 한국 출시 기준 · 서울 운영 DB 구축 및 앱 연결 완료

## 결정한 사항

- 현재 본인 Supabase 계정으로 [Gains & Guide 조직](https://supabase.com/dashboard/org/jwvwaoiogpcqznfvbrvy)을 만들었다. 기존 개발 조직과 운영 조직의 결제·접근 권한을 분리한다.
- 사용자는 가입 없이 시작한다. 운동, 식단, 신체 정보, 러닝 경로는 기기에 저장한다. [개인 기록용 환경](../infra/records/README.md)에서는 사용자가 선택한 근력 운동, 식사, 섭취 목표만 계정으로 옮긴다. 자동 백업은 제공하지 않는다.
- 식품 검색어와 필터, 제품 조회 시 바코드 번호·앱 또는 웹 구분·입력 방식을 서버로 전송한다. 2026-12-23부터 [미등록 번호를 별도로 집계](barcode_misses.md)한다. 이 동작과 기기 변경·앱 삭제 시 개인 기록을 잃을 수 있다는 점을 사용자에게 안내한다.

## 운영 구성과 검증 결과

[gains-and-guide-prod](https://supabase.com/dashboard/project/hbblyyqewpajplfcnrmw)는 [서울 리전](https://supabase.com/docs/guides/platform/regions) `ap-northeast-2`의 무료 프로젝트다. 구축 직후 DB 크기는 315 MB다. [Free 플랜](https://supabase.com/pricing)은 DB 500 MB 한도와 비활성 1주 후 일시중지 가능성을 고려해야 한다. 유료 전환은 하지 않았다.

| 항목 | 확인 결과 |
| --- | --- |
| 공개 데이터 | 식품 358,532건, 고유 코드 358,532개, 검색 색인 358,532건. 원본과 번호·코드 대조 통과 |
| 격리 | 최초 구축 시 public 테이블은 `mfds_food_catalog` 하나. Auth 사용자 0명. 기존 백업, 운동 기록, 퀴즈 데이터는 복제하지 않음 |
| 권한 | RLS 활성화. 익명·로그인 역할 모두 쓰기 불가. 공개 키로 UPDATE 시 401. 보안 경고 0건 |
| 앱 | [식품 검색 기본값](../lib/core/config/food_api_defaults.dart) 교체. 김밥 3,231건, 다음 페이지·편의점 필터·식단 저장·바코드 검증 통과 |
| 보충 검색 | `foods`는 식약처 키가 없을 때 기존 공개 검색 함수로 검색어와 페이지 번호만 전달한다. 외부 API가 지연되면 502가 발생할 수 있다. `products`는 C005 매핑부터 조회하고 Open Food Facts와 USDA로 보완한다. |

저장소 루트의 Supabase CLI는 개인 기록 프로젝트와 연결하지 않는다. 운영 명령은 지원되는 CLI 버전에서 `--remote=hbblyyqewpajplfcnrmw`를 명시한다. 전체 마이그레이션을 운영에 일괄 적용하지 않는다. 최초 구축에는 [식품 카탈로그](../supabase/migrations/20261215083800_mfds_food_catalog.sql)와 [검색 인덱스](../supabase/migrations/20261215085100_index_mfds_search.sql)를 적용했다. [식품 갱신 절차](food_catalog.md)를 참고한다.

2026-12-23에 [C005 바코드 매핑](c005_barcodes.md)과 [비공개 미등록 집계](barcode_misses.md)를 추가했다. 공개 키는 매핑을 읽을 수 있고 집계 스키마에는 접근할 수 없다. 바코드 228,037개 중 19,174개가 기존 식품 10,400개와 연결됐다.

릴리스에서 `SUPABASE_URL`과 `SUPABASE_ANON_KEY`는 비우고 `ENABLE_MEMORY_SYNC`는 꺼 둔다. 식품 요청은 `FOOD_SEARCH_BASE_URL`과 `FOOD_SEARCH_PUBLISHABLE_KEY`만 사용한다.

## 출시 전 확인

- [ ] 운영 조직의 소유 계정을 확인하고 [2단계 인증](https://supabase.com/docs/guides/platform/multi-factor-authentication)을 적용한다. 복구 코드는 별도 보관한다.
- [ ] [서버 시크릿](https://supabase.com/dashboard/project/hbblyyqewpajplfcnrmw/functions/secrets)에 `MFDS_API_KEY`와 `USDA_API_KEY`를 설정한다. `foods/health`의 `configured`가 참이고 실제 검색이 정상인지 확인한 뒤 임시 `PREVIOUS_FOOD_PUBLISHABLE_KEY`와 연동 코드를 정리한다.
- [ ] [Google Play 개발자 계정](google_play_account.md) 유형을 확인하고 출시용 ID와 서명을 준비한다.
- [ ] [Android 자동 백업](https://developer.android.com/identity/data/autobackup)에서 개인 기록을 제외하고 클라우드 백업과 기기 간 이전을 따로 시험한다. 현재 매니페스트에는 제외 규칙이 없다. [출시 점검표](android_launch_review.md)와 함께 확인한다.
