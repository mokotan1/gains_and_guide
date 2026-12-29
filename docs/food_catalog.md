# 음식 검색 운영

앱의 식약처 검색은 Supabase RPC `search_mfds`를 사용한다. 처음 30개와 다음 페이지 유무를 위한 1개를 받는다. 서버를 쓸 수 없으면 로컬 SQLite에서 같은 필터로 찾는다. 로컬에 없는 검색 결과는 다음 오프라인 검색을 위해 저장한다. 일치하는 항목이 없으면 기존 foods 함수를 통해 공공데이터 API에도 질의한다. 기존 v3 설치는 전체 자료를 유지한다. 새 설치는 기본 식품과 음식 분류 200종, 편의점 제품을 포함한 축소본을 사용한다. OCR 유사 식품 추천은 기기에 있는 식품 안에서만 비교한다.

## 공개 데이터 갱신

- 원본은 식품의약품안전처 식품영양성분DB 2026-11-25 자료를 가공한 `assets/data/mfds_foods.sqlite.gz`이다. 식단 기록이나 촬영 이미지를 사용하지 않는다.
- `python scripts/build_mfds_seed.py`로 앱에 넣을 `assets/data/mfds_seed.sqlite.gz`를 생성한다. 원본 스냅샷이 바뀌면 APK의 캐시 파일 버전도 함께 바꾼다. 같은 버전에서는 원본 rowid와 서버 rid가 일치해야 한다.
- 새 운영 DB에는 [운영 문서](launch_database.md)의 식품 카탈로그와 검색 인덱스를 먼저 적용한다. `python scripts/mfds_snapshot.py 1 1000`은 1행부터 최대 1000건을 테이블 컬럼 순서대로 JSON 배열 한 줄씩 출력한다. 마지막 컬럼은 UTF-8 영양성분 JSON을 zlib으로 압축한 뒤 Base64로 인코딩한 값이다. 서버의 관리자 연결에서만 파라미터 방식으로 삽입한다. 동일 스냅샷 재시도 시에만 rid 충돌을 무시한다. 앱 키는 읽기만 허용한다.
- 식품코드가 바뀌면 [C005 바코드 매핑](c005_barcodes.md)도 같은 스냅샷으로 다시 생성한다. [미등록 집계](barcode_misses.md)는 별도 스키마에 유지한다.
- 전체 행 수와 고유 code 수, 기준량을 검사한 후 한 트랜잭션에서 `refresh materialized view mfds_read.names`와 `refresh materialized view mfds_read.counts`를 순서대로 실행한다. 검색어와 필터를 대조하고 공개 키로 쓰기가 불가능한지 확인한다. 갱신은 수동이다.
- products 함수의 USDA_API_KEY는 Supabase 시크릿에 둔다. 키가 없을 때는 [USDA DEMO_KEY](https://fdc.nal.usda.gov/api-guide/)를 사용한다. IP당 시간당 30회, 일 50회 제한이 있으므로 공개 배포 전 전용 키를 설정한다. Open Food Facts 제품 조회는 [공식 API 제한](https://openfoodfacts.github.io/documentation/docs/Product-Opener/api/)을 고려해 실행 인스턴스별 분당 15회로 제한한다. 여러 인스턴스의 합산 한도를 보장하지 않는다.
- `node --test supabase/functions/products/*.test.mjs`와 `flutter test test/features/nutrition`으로 검증한다.
