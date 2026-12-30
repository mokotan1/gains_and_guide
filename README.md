# Gains & Guide

주간 루틴을 짜고 근력 운동, 러닝, 식단을 한곳에 기록하는 Android 앱입니다. 같은 무게로 지난번보다 몇 회 더 들었는지, 이번 주에 얼마나 달렸는지, 오늘 단백질을 얼마나 섭취했는지 확인할 수 있습니다.

**[1.2.29+38](pubspec.yaml)** · Flutter · Android 8.0(API 26) 이상 · [웹에서 시작하기](https://gains-and-guide.vercel.app/) · [Google Play 출시 준비 중](docs/android_launch_review.md)

[최근 변경점](#최근-변경점) · [처음 사용하기](#처음-사용하기) · [웹과 앱 연결](#웹과-앱-연결) · [운동 리포트](#운동-리포트) · [음식 기록](#음식-기록) · [데이터 저장](#데이터-저장)

[저장소 구조](#저장소-구조) · [개발 환경](#개발-환경) · [서버 설정](#서버-설정) · [테스트](#테스트)

## 최근 변경점

**1.2.25+34 이후 가장 큰 변화는 웹 버전입니다.** 헬스장에서 휴대폰으로 기록한 세트를 집에서 PC로 확인하고, 웹에서 입력한 식사를 휴대폰으로 가져올 수 있습니다.

*현재 저장소(1.2.29+38) 기준입니다. 공개 웹과 설치한 앱은 버전에 따라 다를 수 있습니다.*

| 기능 | 달라진 점 |
| --- | --- |
| **웹** | 브라우저에서 세트별 중량·횟수와 끼니별 식사를 기록합니다. 새로고침해도 운동 초안이 남습니다. |
| **동기화** | 개인용 앱에서 완료한 근력 운동과 식사, 섭취 목표를 웹으로 자동 전송할 수 있습니다. |
| **휴식 시간** | 앱과 웹에서 1초부터 99분 59초까지 직접 설정하면 다음 세트에도 같은 시간이 적용됩니다. |
| **5/3/1** | 캘린더 운동을 완료하거나 수행 기록을 가져오면 주차에 맞춰 메인 3세트를 해당 사이클에 연결합니다. |
| **러닝 분석** | 러닝 거리와 유산소 시간을 같은 기간으로 비교합니다. 구간 기록이 없는 조깅도 합산하고 트레드밀 걷기는 따로 셉니다. |
| **바코드** | 같은 번호로 여러 제품이 나오면 제조사와 영양표를 비교해 고를 수 있습니다. |
| **기초대사량** | 식단에서 선택한 날짜로 프로필 계산기를 열어 체성분이나 검사표 수치를 입력할 수 있습니다. |
| **앱 화면** | 앱 아이콘과 시작 화면에 같은 로고를 적용했습니다. 달력에서는 운동을 마친 날에 예정 표시가 체크 표시로 바뀝니다. |

## 처음 사용하기

| 운동 · 세트 기록 | 리포트 · 걸음과 소모 열량 | 식단 · 영양 요약 |
| :---: | :---: | :---: |
| <img src="docs/figures/readme-workout.png" width="258" alt="15세트 중 6세트를 완료한 운동 체크리스트"> | <img src="docs/figures/readme-report.png" width="262" alt="하루 걸음과 현재 및 예상 소모 열량을 비교하는 리포트"> | <img src="docs/figures/readme-nutrition.png" width="201" alt="열량과 탄수화물·단백질·지방 비율을 보여 주는 영양 요약"> |

*Android 화면의 수치는 예시입니다.*

1. **프로그램**에서 난이도와 운동 방식으로 [요일별 프로그램](docs/beginner_workout_cycles.md)을 좁혀 봅니다. 운동일과 휴식일을 확인한 뒤 원하는 일정을 적용합니다. Hevy의 운동 목록과 분할 가이드를 참고한 프로그램도 8개 있습니다. 기구 없이 주 3일 운동하려면 **기구 없는 전신 3일**을 선택하세요.
2. **오늘**에서 예정된 운동을 확인하고 **운동 시작**을 누릅니다. 세트마다 실제 중량과 횟수를 입력하고 운동을 마치면 [운동 평가](docs/workout_evaluation.md)를 볼 수 있습니다.
3. **오늘 → 러닝 시작 · 유산소 기록**에서 유산소 운동을 따로 기록할 수 있습니다. **실외 러닝**은 GPS로 경로·거리·페이스를 기록하고, **트레드밀**은 구간별 시간·속도·경사를 설정합니다. 실내 사이클과 로잉머신도 지원합니다.
4. **식단 → 식사 추가**에서 먹은 음식과 양을 기록합니다. 하루 섭취량과 남은 열량, 끼니별 영양소를 확인합니다.

이미 운동 계획이 있다면 직접 루틴을 만들거나 휴대폰에 동기화된 [삼성·구글 캘린더 일정](docs/external_calendar_import.md)을 계획 또는 수행 기록으로 가져올 수 있습니다. 기본 조회 기간은 오늘부터 30일입니다. 지난 운동을 가져오려면 시작일을 앞당기세요.

## 웹과 앱 연결

[웹 운동 기록](https://gains-and-guide.vercel.app/#workout)에서 중량과 횟수를 입력하고 완료한 세트를 체크하세요. 아래 예시에서 세 번째 세트는 아직 체크하지 않아 운동 요약에는 **14회, 870kg**만 반영됩니다.

![백 스쿼트 60kg 8회와 65kg 6회를 완료하고 휴식을 2분 15초로 설정한 웹 운동 화면](docs/figures/readme-web-workout.png)

[웹 식단](https://gains-and-guide.vercel.app/#nutrition)에서는 음식 이름, 즐겨찾기, 바코드 사진으로 식품을 찾습니다. **하루 식단 기록 완료**를 누른 날만 최근 7일 평균에 포함합니다. 식사를 수정하면 완료 표시가 풀립니다.

### 휴대폰에 기록한 운동과 식사를 웹에서 보기

1. 개인용 앱과 [웹 프로필](https://gains-and-guide.vercel.app/#profile)에서 **웹과 앱 연결**을 열고 같은 로그인 방법과 계정을 선택합니다. 이메일로 가입했다면 인증 메일을 확인하세요. Google·카카오·네이버 로그인은 [설정된 제공자](docs/records_social_login.md)만 사용할 수 있습니다.
2. 앱에서 **웹 자동 동기화**를 켭니다. 이전 내역까지 옮기려면 처음 켤 때 **기존 기록도 함께 보내기**를 선택합니다.
3. 웹의 **운동 내역**이나 **식단**에서 날짜를 선택합니다. 같은 기록의 내용이 서로 다르면 **기록 비교**에서 확인합니다.

**웹에서 앱으로 옮길 때는 수동으로 전송합니다.** 웹에서 날짜를 고르고 **기록 비교 → 계정에 보내기**를 누른 뒤, 앱에서 같은 날짜의 **기록 비교 → 기기에 가져오기**를 선택하세요. [동기화 범위와 문제 해결](infra/records/README.md)

## 운동 리포트

| 리포트 탭 | 확인할 수 있는 내용 |
| --- | --- |
| **루틴 성장** | 종목별 중량·반복 수, 훈련량, 계획 수행률을 봅니다. [5/3/1](docs/routine_progress_metrics.md)은 지난 사이클의 같은 단계끼리 비교합니다. 첫 사이클에는 목표 달성 여부를 보여 주고 디로드 주간은 성장 판정에서 제외합니다. |
| **심폐 지구력** | 유산소 기록을 비교하고 주간 부하를 확인합니다. 빠진 거리나 체감 강도를 보완하면 소모 열량 추정에도 반영됩니다. |
| **소모 열량** | 걸음 수와 기초대사량, 생활 활동과 운동으로 소모한 열량을 확인합니다. 현재까지의 소모량과 하루 예상 소모량을 구분해 보여 줍니다. |

예를 들어 5/3/1 벤치프레스의 지난 사이클 5+ 세트가 75kg × 7회, 이번 5+ 세트가 77.5kg × 7회라면 같은 횟수로 2.5kg을 더 든 셈입니다. 주차가 불분명하거나 연결을 바꿔야 할 때는 **5/3/1 기록 연결·수정**에서 원본 운동을 유지한 채 직접 지정할 수 있습니다.

**심폐 지구력**에서 유산소 시간을 **이번 주 요약**, **4주 추이**, **주별 비교표** 중 하나로 볼 수 있습니다. 러닝 평균 페이스는 시간과 거리가 모두 있는 기록의 총시간을 총거리로 나눠 계산합니다.

### 피로도와 유산소 휴식

- **운동 → 피로도 모니터**에서 **전체 종목**과 **이번 루틴**의 근력 피로도를 각각 확인합니다. 앱은 이번 루틴에 포함된 종목을 기준으로 훈련 부담을 줄이는 기간인 디로드를 제안합니다.
- **심폐 지구력 → 주간 유산소 부하**는 각 운동의 시간(분)에 체감 강도를 곱한 값을 한 주 동안 합산합니다. 직전 4주의 기록이 모두 있으면 주간 평균의 1.3배를 휴식 기준선으로 사용합니다. 직접 기준선을 정할 수도 있습니다.
- 기준선에 도달하면 이번 주에 아직 시작하지 않은 루틴에서 유산소만 빠집니다. 근력 운동과 진행 중인 운동은 유지되며 월요일에 다시 계산합니다.

### 삼성 헬스와 걸음 알림

삼성 헬스에서 Health Connect에 걸음 데이터를 쓰도록 설정하고 Gains & Guide에 읽기 권한을 허용합니다. 앱은 Health Connect에서 삼성 헬스의 하루 합계를 우선 사용합니다. 동기화 시점에 따라 삼성 헬스 화면과 차이가 날 수 있습니다.

**리포트 → 소모 열량**에서 **출처 비교**로 집계값을 확인하거나 **다시 동기화**를 누르세요. **알림창에 오늘 걸음 표시**를 켜면 앱을 열지 않고도 걸음 수를 확인할 수 있습니다.

## 음식 기록

| 입력 방법 | 사용 방법 |
| --- | --- |
| 이름 검색 | 음식명으로 검색하고 자연식품·배달 음식·완제품이나 편의점으로 결과를 좁힙니다. |
| 음식 카메라 | 음식 한 가지를 화면 가운데에 맞추고 추천 후보에서 실제 음식과 섭취량을 선택합니다. |
| 영양표 촬영 | 탄수화물·단백질·지방이 함께 보이게 찍습니다. 제품에 적힌 값으로 저장하려면 **영양표로 직접 기록하기**에서 기준량과 열량을 확인합니다. |
| 탄단지로 찾기 | 촬영한 값이나 직접 입력한 탄수화물·단백질·지방(g)으로 기기에 있는 식품 중 열량 비율이 비슷한 후보를 최대 6개까지 찾습니다. 후보를 선택하면 해당 식품의 영양 정보로 기록됩니다. |
| 바코드 | 바코드를 비추거나 숫자를 입력합니다. 미등록 제품은 영양표를 촬영해 연결하면 다음에 같은 번호로 불러올 수 있습니다. |

**영양표에 적힌 기준량과 실제 먹은 양을 구분하세요.** 예를 들어 100g당 250kcal인 제품을 60g 먹었다면 기록되는 열량은 150kcal입니다. 열량이 비어 있으면 직접 입력한 탄수화물·단백질·지방으로 계산한 열량을 적용할 수 있습니다. 읽히지 않은 성분은 빈칸으로 남기거나 유사 식품으로 보완할 수 있습니다. 보완한 값은 추정치로 표시됩니다.

## 데이터 저장

운동과 식단은 회원가입 없이 기록할 수 있습니다. 자동 동기화는 처음에 꺼져 있습니다.

| 저장 위치 | 남는 기록 |
| --- | --- |
| Android 기기 | 운동·식단·신체 정보·러닝 경로가 남습니다. 운동 초안, 러닝 경로, 사진, 신체 측정값과 건강 앱 원본은 자동 전송하지 않습니다. |
| 웹 브라우저 | 웹에서 작성한 기록과 직접 가져온 사본은 로그아웃해도 남습니다. 사이트 데이터를 지우면 브라우저에만 있던 기록은 사라집니다. |
| 연결한 계정 | 앱에서 전송한 기록은 로그아웃하면 웹 화면에서 사라집니다. 기기에서 원본을 삭제해도 계정에 보낸 사본은 남습니다. |

자동 동기화로 기기 전체를 복원할 수는 없습니다. 앱 삭제나 기기 변경 전에는 [기록 공유](docs/activity_export.md)에서 필요한 기간과 항목을 골라 따로 보관하세요.

- **식품 검색** · 검색어와 필터를 서울 리전의 Supabase로 보내 [식약처 식품영양성분DB](docs/food_api.md) 358,532건(2026년 11월 25일 기준)을 검색합니다. 오프라인에서는 새 설치에 포함된 23,694건과 기기에 저장된 검색 결과를 조회합니다. 기존 설치의 전체 DB는 유지합니다.
- **카메라** · Android 기기에서 CameraX로 촬영하고 SigLIP 2로 음식 200종을 분류합니다. 한국어 영양표는 PaddleOCR과 ML Kit로 교차 확인하고 바코드는 ZXing으로 읽습니다. 사진과 OCR 원문은 서버로 보내지 않습니다.
- **제품 조회** · 기기에 저장한 제품을 먼저 찾습니다. 서버에서는 [식약처 C005](https://www.foodsafetykorea.go.kr/api/openApiInfo.do?svc_no=C005)와 식품영양성분DB를 연결한 자료, [Open Food Facts](https://world.openfoodfacts.org/), [USDA FoodData Central](https://fdc.nal.usda.gov/)을 사용합니다. [미등록 번호](docs/barcode_misses.md)는 개인 식단과 분리해 앱·웹과 입력 방식별로 집계합니다.

## 저장소 구조

[기술 스택과 실행 환경](docs/tech_stack.md)에서 앱·웹의 저장 구조, 기존 서버, Cloudflare 이관 경로를 한눈에 볼 수 있습니다.

| 영역 | 주요 경로 |
| --- | --- |
| Flutter 앱 | [시작점](lib/main.dart) · [기능별 화면과 로직](lib/features/) · [공통 코드](lib/core/) · [테스트](test/) |
| Android | [네이티브 코드와 리소스](android/app/src/main/) · [기기 테스트](android/app/src/androidTest/) |
| 웹 | [실행 방법](apps/web/README.md) · [화면과 로직](apps/web/src/) · [브라우저 테스트](apps/web/e2e/) |
| 운영 콘솔 | [로컬 데모](apps/admin/README.md) · [가입·활동 지표와 합성 데이터](apps/admin/data/README.md) · [관리자 화면](apps/admin/ui/) |
| CI/CD | [검사와 미리보기 절차](docs/ci_cd.md) · [GitHub Actions](.github/workflows/ci.yml) |
| 식품 검색과 바코드 | [식품 데이터](assets/data/) · [서버 함수](supabase/functions/) · [DB 변경 이력](supabase/migrations/) |
| 개인 기록 동기화 | [서버와 로컬 테스트](infra/records/) · [API 명세](shared/api-contracts/) · [예제 데이터](shared/fixtures/) |
| 시즌 3대 기록·인증·식품 검색 | [Python 서버](backend_ai/) · [서버 테스트](backend_ai/tests/) |
| 식품·인증·기록 API 이관 | [Worker와 로컬 플레이 테스트](apps/api/README.md) · [이관 워크플로](.github/workflows/strength-pilot.yml) |
| 개발 자료 | [기능별 문서](docs/) · [데이터 가공과 관리 스크립트](scripts/) |

## 개발 환경

Flutter 3.38.5, JDK 17, Android SDK 환경에서 확인했습니다. 카메라와 걸음 연동을 테스트할 때는 실제 Android 기기를 권장합니다.

```sh
git clone https://github.com/mokotan1/gains_and_guide.git
cd gains_and_guide
flutter doctor -v
flutter pub get
flutter devices
flutter run
```

여러 기기가 연결돼 있으면 `flutter run -d <기기 ID>`로 대상을 지정합니다. Android SDK나 Flutter 경로 오류가 발생하면 `android/local.properties`의 `sdk.dir`과 `flutter.sdk`를 로컬 설치 경로에 맞춥니다.

디버그 APK는 `flutter build apk --debug`로 생성하며 결과는 `build/app/outputs/flutter-apk/app-debug.apk`에 저장됩니다.

**스토어 배포 전**에는 [Google Play 개발자 계정 유형](docs/google_play_account.md)을 확인하고 [출시 점검표](docs/android_launch_review.md)에 따라 앱 ID, 서명, 기존 기록 이전 방법을 확정해야 합니다. 현재 [Android 빌드 설정](android/app/build.gradle.kts)은 릴리스에도 디버그 서명을 사용합니다.

## 서버 설정

[통합 API Worker](apps/api/README.md)에서 식품·바코드 검색, 로그인, 운동·식단·목표 전송을 처리할 수 있습니다. Flutter와 웹은 `GG_API_ORIGIN`으로 새 서버를 선택합니다. 이관 워크플로는 실제 Worker 번들을 구동해 계정 분리, 전송 재시도와 복원, 모바일·데스크톱 화면을 검사합니다.

[Cloudflare와 자체 도메인 이전 계획](docs/cloudflare_migration.md)에 현재 서버별 역할, 이전 순서, 검증 기준과 복구 방법을 정리했습니다. 현재 웹은 Vercel, 식품과 개인 기록은 별도 Supabase 프로젝트를 사용합니다. [Cloudflare 미리보기](https://gains-guide-web-preview.gains-guide.workers.dev/)는 로그인과 서버 전송을 끈 별도 정적 웹입니다. 새 앱의 기본 설정에서 Render와 시즌 대회는 제외했습니다.

[개인 기록과 로컬 테스트](infra/records/README.md)를 분리했습니다. 기존 기록은 개인용 빌드에서 열립니다. 릴리스는 기본적으로 개인용이며 디버그에서는 `flutter run --dart-define=RECORDS_TARGET=personal`로 실행합니다. 일반 `flutter run`은 별도 테스트 DB를 엽니다.

기본 빌드는 [서울 식품 검색 서버](docs/launch_database.md)에 연결됩니다. 개인 기록 동기화는 기본적으로 꺼져 있습니다. 다른 서버를 연결할 때는 [앱 설정](lib/core/config/app_config.dart)의 값을 `flutter run --dart-define=이름=값`으로 지정합니다.

- `FOOD_SEARCH_BASE_URL`은 식품 검색 주소입니다. Supabase 주소 형식은 `https://<프로젝트 ID>.supabase.co/functions/v1`입니다.
- `FOOD_SEARCH_PUBLISHABLE_KEY`에는 식품 검색 프로젝트의 공개 키를 넣습니다.
- `SUPABASE_URL`과 `SUPABASE_ANON_KEY`는 로그인 세션을 사용하는 개인 운동 기록 동기화에 씁니다.
- `API_BASE_URL`과 `API_TIMEOUT_SECONDS`는 별도 백엔드 주소와 요청 제한 시간(초)입니다.

식약처와 USDA의 API 키는 서버 시크릿으로 관리합니다. 식약처 데이터 사본은 수동으로 갱신합니다. USDA 전용 키가 없으면 사용량이 제한된 데모 키를 사용합니다.

- [식품 DB 구축과 갱신](docs/food_catalog.md) · [카메라 모델과 라이선스](docs/food_camera.md)
- [건강 데이터 권한](docs/health_platform_setup.md) · [근력 기록 동기화](docs/workout_remote_sync.md) · [기존 기록 이전](docs/strength_history_import.md)

## 테스트

저장소 루트에서 실행합니다. 식품 검색과 바코드 API 테스트는 TypeScript 파일을 직접 실행할 수 있는 Node.js 환경에서 확인합니다.

```sh
dart scripts/export_exercise_names.dart --check
dart analyze lib test scripts/export_exercise_names.dart
flutter test
node --test supabase/functions/foods/handler.test.ts supabase/functions/products/product.test.mjs
```

Python 3.11 가상환경에서는 다음 명령으로 운영 DB에 연결하지 않고 API를 검사합니다.

```sh
cd backend_ai
python -m pip install -r requirements-test.txt -c requirements.lock
python -m unittest discover -s tests
```

실제 Supabase 검색 결과를 선택하고 섭취량에 따른 열량 계산과 저장까지 확인하려면 다음 테스트를 별도로 실행합니다. 검색은 네트워크를 사용하고 식단은 테스트용 메모리에만 저장합니다.

```sh
flutter test --dart-define=LIVE_FOOD_API=true test/features/nutrition/presentation/food_search_live_test.dart
```
