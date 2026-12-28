# Gains & Guide

주간 루틴을 짜고 근력 운동, 러닝, 식단을 한곳에 기록하는 Android 앱입니다. 지난번과 같은 운동에서 중량과 횟수가 어떻게 달라졌는지, 이번 주 유산소 운동량이 평소와 얼마나 다른지 확인할 수 있습니다.

**1.2.25+34** · Flutter · Android 8.0(API 26) 이상 · [Google Play 출시 준비 중](docs/android_launch_review.md)

[처음 사용하기](#처음-사용하기) · [운동 리포트](#운동-리포트) · [음식 기록](#음식-기록) · [데이터 저장](#데이터-저장) · [개발 환경](#개발-환경) · [서버 설정](#서버-설정) · [테스트](#테스트)

| 운동 · 세트 기록 | 리포트 · 걸음과 소모 열량 | 식단 · 영양 요약 |
| :---: | :---: | :---: |
| <img src="docs/figures/readme-workout.png" width="258" alt="15세트 중 6세트를 완료한 운동 체크리스트"> | <img src="docs/figures/readme-report.png" width="262" alt="하루 걸음과 현재 및 예상 소모 열량을 비교하는 리포트"> | <img src="docs/figures/readme-nutrition.png" width="201" alt="열량과 탄수화물·단백질·지방 비율을 보여 주는 영양 요약"> |

*화면에 표시된 수치는 테스트용 예시입니다.*

## 처음 사용하기

1. **프로그램**에서 난이도와 운동 방식으로 [요일별 프로그램](docs/beginner_workout_cycles.md)을 좁혀 봅니다. 운동일과 휴식일을 확인한 뒤 원하는 일정을 적용합니다. Hevy의 운동 목록과 분할 가이드를 참고한 프로그램도 8개 있습니다. 기구 없이 주 3일 운동하려면 **기구 없는 전신 3일**을 선택하세요.
2. **오늘**에서 예정된 운동을 확인하고 **운동 시작**을 누릅니다. 세트마다 실제 중량과 횟수를 입력하고 운동을 마치면 [운동 평가](docs/workout_evaluation.md)를 볼 수 있습니다.
3. **오늘 → 러닝 시작 · 유산소 기록**에서 유산소 운동을 따로 기록할 수 있습니다. **실외 러닝**은 GPS로 경로·거리·페이스를 기록하고, **트레드밀**은 구간별 시간·속도·경사를 설정합니다. 실내 사이클과 로잉머신도 지원합니다.
4. **식단 → 식사 추가**에서 먹은 음식과 양을 기록합니다. 하루 섭취량과 남은 열량, 끼니별 영양소를 확인합니다.

이미 운동 계획이 있다면 직접 루틴을 만들거나 휴대폰에 동기화된 [삼성·구글 캘린더 일정](docs/external_calendar_import.md)을 검토한 뒤 계획 또는 수행 기록으로 가져올 수 있습니다.

## 운동 리포트

| 리포트 탭 | 확인할 수 있는 내용 |
| --- | --- |
| **루틴 성장** | 종목별 중량·반복 수, 훈련량, 계획 수행률을 봅니다. [5/3/1](docs/routine_progress_metrics.md)은 지난 사이클의 같은 단계끼리 비교합니다. 첫 사이클에는 목표 달성 여부를 보여 주고 디로드 주간은 성장 판정에서 제외합니다. |
| **심폐 지구력** | 유산소 기록을 비교하고 주간 부하를 확인합니다. 빠진 거리나 체감 강도를 보완하면 소모 열량 추정에도 반영됩니다. |
| **소모 열량** | 걸음 수와 기초대사량, 생활 활동과 운동으로 소모한 열량을 확인합니다. 현재까지의 소모량과 하루 예상 소모량을 구분해 보여 줍니다. |

주간 활동은 **이번 주 요약**, **4주 추이**, **주별 비교표** 중에서 선택할 수 있습니다.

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

**영양표에 적힌 기준량과 실제 먹은 양을 구분하세요.** 예를 들어 100g당 250kcal인 제품을 60g 먹었다면 기록되는 열량은 150kcal입니다. 읽히지 않은 성분은 빈칸으로 남기거나 유사 식품으로 보완할 수 있습니다. 보완한 값은 추정치로 표시됩니다.

## 데이터 저장

기본 빌드는 회원가입 없이 사용합니다. 운동·식단·신체 정보·러닝 경로는 기기에 저장합니다. 개인용 앱은 **프로필 → 웹과 앱 연결 → 웹 자동 동기화**에서 완료한 근력 운동, 식사, 섭취 목표를 웹으로 보낼 수 있습니다. 처음 켤 때 기존 기록을 포함할지 선택합니다. 전체 기기 백업은 지원하지 않으므로 앱 삭제나 기기 변경 전에 필요한 기록을 따로 보관하세요. [기록 공유](docs/activity_export.md)에서 기간과 항목을 선택할 수 있습니다.

- **식품 검색** · 검색어와 필터를 서울 리전의 Supabase로 보내 [식약처 식품영양성분DB](docs/food_api.md) 358,532건(2026년 11월 25일 기준)을 검색합니다. 오프라인에서는 새 설치에 포함된 23,694건과 기기에 저장된 검색 결과를 조회합니다. 기존 설치의 전체 DB는 유지합니다.
- **카메라** · Android 기기에서 CameraX로 촬영하고 SigLIP 2로 음식 200종을 분류합니다. 한국어 영양표는 PaddleOCR과 ML Kit로 교차 확인하고 바코드는 ZXing으로 읽습니다. 사진과 OCR 원문은 서버로 보내지 않습니다.
- **제품 조회** · 기기에 저장한 제품을 먼저 찾습니다. 새 제품은 바코드 번호로 Supabase를 통해 [Open Food Facts](https://world.openfoodfacts.org/)와 [USDA FoodData Central](https://fdc.nal.usda.gov/)을 순서대로 조회합니다.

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

[개인 기록과 로컬 테스트](infra/records/README.md)를 분리했습니다. 기존 기록은 개인용 빌드에서 열립니다. 릴리스는 기본적으로 개인용이며 디버그에서는 `flutter run --dart-define=RECORDS_TARGET=personal`로 실행합니다. 일반 `flutter run`은 별도 테스트 DB를 엽니다.

기본 빌드는 [서울 식품 검색 서버](docs/launch_database.md)에 연결됩니다. 개인 기록 동기화는 기본적으로 꺼져 있습니다. 다른 서버를 연결할 때는 [앱 설정](lib/core/config/app_config.dart)의 값을 `flutter run --dart-define=이름=값`으로 지정합니다.

| 설정 | 용도 |
| --- | --- |
| `FOOD_SEARCH_BASE_URL` | 공개 식품 검색 주소. Supabase에서는 `https://<프로젝트 ID>.supabase.co/functions/v1` 형식을 사용합니다. |
| `FOOD_SEARCH_PUBLISHABLE_KEY` | 식품 검색 프로젝트의 공개 키 |
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | 로그인 세션을 사용하는 개인 운동 기록 동기화 |
| `API_BASE_URL`, `API_TIMEOUT_SECONDS` | 별도 백엔드 주소와 요청 제한 시간(초) |

식약처와 USDA의 API 키는 서버 시크릿으로 관리합니다. 식약처 데이터 사본은 수동으로 갱신합니다. USDA 전용 키가 없으면 사용량이 제한된 데모 키를 사용합니다.

- [식품 DB 구축과 갱신](docs/food_catalog.md) · [카메라 모델과 라이선스](docs/food_camera.md)
- [건강 데이터 권한](docs/health_platform_setup.md) · [근력 기록 동기화](docs/workout_remote_sync.md) · [기존 기록 이전](docs/strength_history_import.md)

## 테스트

저장소 루트에서 실행합니다. 식품 검색과 바코드 API 테스트는 TypeScript 파일을 직접 실행할 수 있는 Node.js 환경에서 확인합니다.

```sh
dart analyze lib test
flutter test
node --test supabase/functions/foods/handler.test.ts supabase/functions/products/product.test.mjs
```

실제 Supabase 검색 결과를 선택하고 섭취량에 따른 열량 계산과 저장까지 확인하려면 다음 테스트를 별도로 실행합니다. 검색은 네트워크를 사용하고 식단은 테스트용 메모리에만 저장합니다.

```sh
flutter test --dart-define=LIVE_FOOD_API=true test/features/nutrition/presentation/food_search_live_test.dart
```
