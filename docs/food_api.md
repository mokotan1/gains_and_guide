# 식약처 음식 검색 — Supabase 서울 운영 구성

2026-12-17 기준 [서울 운영 DB](launch_database.md)에 식품 검색과 제품 조회를 배포했다.

## 앱 식품 검색

앱은 식약처 공개 CSV에서 만든 2026-11-25 수록본 358,532건을 서울 서버에서 검색한다. 새 설치에는 23,694건이 포함되며 조회한 식품은 기기에 캐시한다. [통합식품영양성분](https://www.data.go.kr/data/15100064/standard.do)과 [원재료성 식품](https://www.data.go.kr/data/15100065/standard.do)을 식품코드로 연결했다. 식품 검색 화면의 이름 검색, 식품군, 편의점 필터는 온라인 검색을 우선하고 실패 시 기기 수록본에서 조회한다. 전체 탭에서 수록본에 없는 검색어는 기존 실시간 API로 보완한다.

수록본 검색은 현재 조건에 맞는 전체 건수를 표시하고 스크롤이 목록 끝에 가까워지면 다음 30건을 자동으로 읽는다. 실시간 검색은 현재 불러온 건수를 표시하며 API의 `nextPage`가 있는 동안 다음 페이지를 이어서 읽는다. 다음 페이지 로딩이 실패하면 이미 표시된 결과를 유지하고 재시도할 수 있다.

식품군과 편의점은 여러 분류를 동시에 가질 수 있다. 편의점 연계 284건은 제품명과 유통 정보에서 확인한 판매처를 표시한다. 1인분 또는 1회량과 열량을 합산할 수 있는 238,419건은 참고량, 환산 열량, 근거를 표시한다. 나머지는 `1인분 확인 필요`로 표시하며 식사 기록 화면에서 사용자가 실제 먹은 양을 입력할 수 있다.

수록본을 갱신하려면 분류·계산 기준으로 생성한 `food-category-serving.csv`, 통합 원본, `processed-source-1.csv`, `food-source-1.csv`, `raw-source-*.csv`를 같은 디렉터리에 두고 `python scripts/build_mfds_food_catalog.py <원본 디렉터리>`를 실행한다. 빌더는 `assets/data/mfds_foods.sqlite.gz`, 실시간 API용 `category_bands.ts`, `outputs/nutrient-imputation-report.json`과 `.md`를 생성한다. 앱이 새 수록본을 풀도록 `mfds_food_catalog.dart`의 캐시 파일 이름도 바꾼다.

## 실시간 API 요청 경로

앱 FoodSearchRepository → Supabase /functions/v1/foods/search?q=음식명 → 식약처 FoodNtrCpntDbInfo03/getFoodNtrCpntDbInq03.

- 서버: https://hbblyyqewpajplfcnrmw.supabase.co/functions/v1
- 데이터 출처: [식품의약품안전처_식품영양성분DB정보 15127578](https://www.data.go.kr/data/15127578/openapi.do)
- 식약처 인증키는 서버의 `MFDS_API_KEY`에 둔다. 이 값이 없고 `PREVIOUS_FOOD_PUBLISHABLE_KEY`가 설정돼 있으면 기존 공개 함수로 검색어와 페이지 번호만 보낸다. 직접 키를 등록하면 이 경로는 자동으로 비활성화된다.
- 앱은 공개용 sb_publishable_ 키를 apikey 헤더로 보내고, 함수가 프로젝트의 공개 키 목록과 비교한다. verify_jwt=false인 이유는 새 publishable 키가 JWT가 아니기 때문이다. 인증 검사는 함수 안에서 수행한다.
- 음식 검색은 기존 Render 주소 및 로그인 토큰과 별도 클라이언트를 사용한다. 사용자 운동·식단 DB를 조회하거나 업로드하지 않는다.
- 앱 설정은 FOOD_SEARCH_BASE_URL, FOOD_SEARCH_PUBLISHABLE_KEY 빌드 변수로 변경할 수 있다. 앱 기본값은 lib/core/config/food_api_defaults.dart에 있다. 식약처 인증키나 관리자 키는 포함하지 않는다.

## 열량과 오류 처리

식약처의 SERVING_SIZE에서 기준량과 g/ml 단위를 읽고 AMT_NUM1을 해당 기준량의 kcal로 사용한다. 앱은 기준 열량 × 먹은 양 ÷ 기준량으로 계산한다. 출처·자료 기준일·제조사와 계산 기준은 기록 당시 스냅샷으로 저장한다.

오프라인 수록본과 실시간 응답의 선택적 `nutrients`는 같은 기준량당 영양성분을 담는다. `0`은 원문 값이 0일 때만 저장하고, 누락·공란은 항목을 생략한다. 실시간 API는 `AMT_NUM14`의 비타민 A(μg RAE)를 사용한다. `AMT_NUM15`는 별도의 비타민 A(μg)이며, 레티놀은 `AMT_NUM16`, 트랜스지방산은 `AMT_NUM25`다. 앱 DB v30은 식사 기록과 즐겨찾기에 선택적 `nutrients_json`을 추가한다. 합계는 섭취량으로 환산한 추정치이며 조리법·브랜드에 따라 달라질 수 있다.

기준량이나 열량이 불분명하면 임의로 0 kcal를 만들지 않는다. 인증 실패, API 오류, 시간 초과는 검색 결과 없음과 구분하며 기존 직접 입력을 계속 사용할 수 있다. Release Android manifest에도 인터넷 권한을 명시했다.

## 누락 영양성분 추정과 범위

수록본 v3과 실시간 API는 원문에서 빠진 영양성분에 같은 데이터구분의 측정 중앙값을 사용한다. 동일 단위의 대표식품 표본 10건 이상, 소분류 10건 이상, 대표식품 5건 이상 순으로 찾은 뒤 g/ml 통합 표본을 검토한다. `_e`는 중앙값, p10, p90, 표본 수, 분류 출처, 신뢰도를 저장한다. 동일 단위의 대표식품 표본이 10건 이상이면 중간(`m`)이다. 소분류·소표본·통합 단위·이름으로 추론한 분류는 낮음(`l`)이다. 원문 값은 0을 포함해 그대로 보존한다.

`_r`과 `_rs`는 20건 이상 측정된 분류의 열량과 단백질·지방·탄수화물 사분위 범위 및 출처를 담는다. 일일·끼니 합계는 섭취량에 맞춰 측정값과 추정 중앙값을 각각 합산한다. 범위 합계에는 측정값에 곱한 분류 범위와 추정 p10–p90을 더한다. 기존 `nutrients_json` 스냅샷에서 추정 필드가 없어도 읽을 수 있다.

공식 응답에서는 `DB_GRP_CM`, `FOOD_REF_NM`, `FOOD_CAT3_NM`을 사용한다. 분류 필드가 비어 있으면 식품명에서 두 글자 이상의 가장 긴 대표식품명을 찾아 추정을 보완한다. 앱은 실시간 응답을 식품코드로 수록본과 대조해 같은 단위의 누락 데이터를 보완하고, 기준량이 다르면 해당 양으로 환산한다. [식약처 API 응답 정의](https://www.data.go.kr/data/15127578/openapi.do)

358,532건에서 칼슘 수치의 보유율은 4.57%에서 95.32%로, 철은 3.69%에서 94.31%로, 식이섬유는 4.78%에서 96.41%로 높아졌다. 측정값 약 30%를 가린 검증에서 칼슘의 중앙 상대오차는 38.46%, p10–p90 포함률은 77.38%였다. 비타민 C의 중앙 상대오차는 56.01%, 포함률은 79.13%였다. 검증 보고서에는 영양성분별 보유율, ±25%·±50% 이내 비율, 포함률이 있다.

## 1회량 우선 입력과 없는 정보의 처리

2026-12-07 공식 포털 원문에 포함된 Swagger 응답 정의를 직접 확인했다. [식약처 API 문서](https://www.data.go.kr/data/15127578/openapi.do)는 `SERVING_SIZE`를 **영양성분함량기준량**, `DISH_ONE_SERVING`을 **1회분량 참고량**, `NUTRI_AMOUNT_SERVING`을 **1회 섭취참고량**, `Z10500`을 **식품중량**으로 정의한다. 따라서 기준량이나 식품중량을 1인분으로 간주하지 않는다. 총내용량과 1회 섭취참고량을 구분하는 설명은 [식약처 영양표시 안내](https://www.foodsafetykorea.go.kr/upload/20180629/nutrition/content/20250729.pdf)에서도 확인할 수 있다.

함수는 `DISH_ONE_SERVING`, `NUTRI_AMOUNT_SERVING` 순으로 명시적인 g/ml 수치를 찾는다. `210g`, `200ml`, `1공기(210g)` 같은 값을 영양 기준과 **같은 단위일 때만** 사용한다. 공식 스키마에 단위가 없는 숫자의 단위는 정의되어 있지 않으므로 숫자만 있는 값, 범위, `1식`, g↔ml 변환은 추정하지 않는다. `Z10500`으로 누락을 채우지 않는다. 원래의 기준량·기준 열량을 유지하면서 `servingQuantity`, `servingDescription`, `servingSource`를 선택적 응답 필드로 추가했다.

실제 공식 상세 화면에서도 차이가 확인된다. [김밥 D101-007000000-0001](https://various.foodsafetykorea.go.kr/nutrient/general/food/detail.do?searchFoodCd=D101-007000000-0001&searchRegionCd=ZZ&searchMonthCd=AVG)은 영양 기준 100g, 1회 섭취참고량 `-`였다. 반면 [우유 P119-101010100-0218](https://various.foodsafetykorea.go.kr/nutrient/general/food/detail.do?searchFoodCd=P119-101010100-0218&searchRegionCd=ZZ&searchMonthCd=AVG)은 1회 섭취참고량 `200ml`였다. 이 자료는 모든 음식에 공통인 평균 1인분을 보장하지 않는다.

배포된 foods v2의 실제 검색 첫 페이지에서는 김밥 30개 중 변환 가능한 공식 1회량 0개, 우유 29개 중 0개, 쌀밥 30개 중 27개를 확인했다. 공식 사이트에 1회량이 있어도 영양 기준이 g이고 1회량이 ml이면 환산하지 않는다. 이 수치는 해당 시점·검색 페이지의 관측값이며 전체 DB의 지원율이 아니다. 공개 응답은 `outputs/food-serving-live-response.json`에 저장했다.

- 공식 1회량이 있는 결과는 해당 참고량과 환산 kcal를 먼저 보여 준다. 선택하면 1회량을 채우고 0.5/1/1.5/2회 또는 직접 입력한 배수로 계산한다. 중량을 바꾸면 배수도 함께 갱신된다.
- 공식 1회량이 없는 결과는 `1회량 정보 없음`을 표시하고 먹은 양을 비워 둔다. 사용자는 g/ml로 먹은 양을 적거나 `내가 정한 1회량`을 지정할 수 있다. 이 값은 공식 평균량과 구분해 표시한다.
- 사용자가 정한 1회량은 같은 사용자·식품 ID·단위의 최근 저장 기록에서 재사용한다. 열량과 출처는 새 검색 결과의 실제 영양 기준을 사용한다. AI·로컬 모델·유료 서비스는 사용하지 않는다.
- 기록은 기존 g/ml 섭취량과 영양 기준을 유지한다. 선택적 `food_entries.food_serving_json`에 1회량·원문 설명·공식 필드명 또는 `user` 출처를 함께 저장한다. v22의 nullable 열로 이전 기록을 유지하며, 누락되거나 손상된 선택 정보는 기존 식사 열량 계산에 영향을 주지 않는다.

## 무료 사용량 관리

함수 인스턴스 안에서 성공한 검색 페이지를 10분간 최대 200개 캐싱하고 같은 페이지의 동시 요청을 합친다. 새 식약처 요청은 인스턴스당 분당 30개로 제한한다. 캐시는 영구 저장이나 전역 호출 제한이 아니며 재시작·다른 인스턴스에서는 다시 조회할 수 있다. 식약처 요청당 호출 시간은 8초, 원본 응답은 2 MB이며 응답 한 페이지는 최대 30건이다.

Supabase 무료 프로젝트는 [1주 비활성 시 중지될 수 있다](https://supabase.com/pricing). 무료 구성을 유지하고 공개 출시 전에 가용성·호출량·요금을 검토한다.

## 검증

```powershell
node --experimental-strip-types --test supabase/functions/foods/handler.test.ts
flutter test --no-pub
flutter test --no-pub --dart-define=LIVE_FOOD_API=true test/features/nutrition/presentation/food_search_live_test.dart
```

서버 계약 검사는 영양성분 추정·공개 키 검사·모호한 단위/열량·1회량과 포장 중량의 구분·인코딩·캐시·동시 요청·오류 은닉·호출 제한을 확인한다. 라이브 검사는 실제 앱 저장소로 받은 Supabase 검색 결과를 음식 추가 화면에 전달해 식품 선택·섭취량·열량 계산·테스트용 메모리 저장을 검증한다. 휴대폰 개인 DB를 사용하는 테스트가 아니다.

이전 개발 서버 검증 당시 김밥 검색 30개, 인증 없는 요청 401, 상태 조회 200과 configured=true를 확인했다. 서울 운영 서버의 현재 결과는 [운영 문서](launch_database.md)에 있다. 공개 식품 응답은 outputs/food-search-live-response.json에 있으며 인증키는 저장하지 않았다.

이전 개발 서버의 비공개 백업 테이블 3개의 RLS 정책 없음 INFO는 클라이언트 접근을 차단한 기존 설계다. 이번 함수는 해당 테이블을 읽거나 정책을 변경하지 않는다.

이전 Python 어댑터의 개별 검증 도구 backend_ai/scripts/check_food_api.py는 보존했지만 앱 음식 검색의 배포 경로는 Supabase 함수다.

## 이전 개인 테스트 APK

개인 테스트 버전 **1.2.1+9**의 ARM64 release APK는 **26,340,735바이트**다. ‘핵심 먼저’ 견본의 본문 19px·카드 간격 12px와 공통 카드 레이아웃을 운동·피로도·식단·캘린더·프로필에 적용했다. 음식 검색·선택과 먹은 양 입력을 나누고 출처·1회량·계산 기준은 펼쳐 볼 수 있게 정리했다.

전체 Flutter 테스트 **695개**, 별도 실제 음식 검색 화면 검사 1개, 실제 Flutter 화면 렌더링 검사가 통과했다. 변경 앱 파일과 테스트의 정적 분석은 정상이다. 320px 화면에서 1.3/1.6배 시스템 글자를 검증했고, 412px에서는 세트 수치와 칼로리 보조 수치를 나란히 배치했다. 프로필의 계정 전환 시 늦은 조회·저장 결과와 초기 설정 진입도 보완했다.

저장 스키마는 v23 그대로이며 기존 운동·음식 기록과 서버 설정을 변경하지 않았다. 앞 버전의 실제 일정 13건 파서·저장 검증과 음식 서버 계약 검증은 각각 outputs/calendar-import-v2-build-receipt.json 및 기존 검사에 남겨 둔다. 이번 기본 전체 실행에서 비공개 실제 일정 검사는 선택 실행 항목으로 제외했다.

APK의 버전·권한·ZIP 무결성·16 KB 정렬·v2 서명과 기존 휴대폰 백업 인증서 일치를 확인했다. [개인 테스트용 APK 다운로드](https://drive.google.com/file/d/1ZM4aK7f7x-EgT_9kxCxeGFfFlrHo7Pt8/view?usp=drivesdk). Drive에서 로컬과 크기·MD5·SHA-256 일치를 확인했으며 소유자 권한으로 보관한다. ADB 연결 기기가 없어 실제 휴대폰 설치·실행은 미검증이다. 기존 앱 삭제나 데이터 초기화 없이 업데이트한다.

현재 검증 영수증은 outputs/readability-build-receipt.json, 음식 API 연결 상태는 outputs/food-api-connection-status.json이다. [캘린더 구현 범위](external_calendar_import.md)도 참고한다. 무료 Supabase 구성을 유지한다.
