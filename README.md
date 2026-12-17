# Gains & Guide

운동 계획을 세우고 세트별 수행 기록과 식단을 함께 관리하는 Android 앱입니다. 오늘 먹은 열량을 현재까지의 소모량과 비교하고, 하루가 끝날 때의 예상 소모량도 확인할 수 있습니다.

**1.2.23+32** · Flutter · Android 8.0(API 26) 이상

[처음 사용하기](#처음-사용하기) · [음식 기록](#음식-기록) · [개발 환경](#개발-환경) · [서버 설정](#서버-설정) · [테스트](#테스트)

| 운동 · 세트 기록 | 리포트 · 걸음과 소모 열량 | 식단 · 영양 요약 |
| :---: | :---: | :---: |
| <img src="docs/figures/readme-workout.png" width="258" alt="15세트 중 6세트를 완료한 운동 체크리스트"> | <img src="docs/figures/readme-report.png" width="262" alt="하루 걸음과 현재 및 예상 소모 열량을 비교하는 리포트"> | <img src="docs/figures/readme-nutrition.png" width="201" alt="열량과 탄수화물·단백질·지방 비율을 보여 주는 영양 요약"> |

*화면에 표시된 수치는 테스트용 예시입니다.*

## 처음 사용하기

1. **프로그램**에서 [요일별 프로그램](docs/beginner_workout_cycles.md)을 선택하거나 직접 루틴을 만듭니다. 휴대폰에 동기화된 [삼성·구글 캘린더 일정](docs/external_calendar_import.md)도 운동별로 확인한 뒤 계획이나 수행 기록으로 가져올 수 있습니다.
2. **오늘**에서 예정된 운동을 확인합니다. **운동**에서 **운동 시작**을 누르면 세트별 체크리스트가 활성화됩니다. 실제 중량과 횟수를 입력하고 운동을 마치면 [운동 평가](docs/workout_evaluation.md)를 확인할 수 있습니다.
3. **식단 → 식사 추가**에서 먹은 음식과 양을 기록합니다. 하루 섭취량과 남은 열량, 끼니별 영양소를 확인합니다.
4. **리포트**에서 루틴 총볼륨과 심폐 지구력의 변화를 살펴봅니다. **소모 열량**을 선택하면 하루 걸음, 기초대사량, 생활 활동과 운동으로 소모한 열량을 볼 수 있습니다.

### 삼성 헬스와 걸음 알림

삼성 헬스에서 Health Connect에 걸음 데이터를 쓰도록 설정하고 Gains & Guide에 읽기 권한을 허용합니다. 앱은 Health Connect에서 삼성 헬스의 하루 합계를 우선 사용합니다. 동기화 시점에 따라 삼성 헬스 화면과 차이가 날 수 있습니다.

**리포트 → 소모 열량**에서 **출처 비교**로 집계값을 확인하거나 **다시 동기화**를 누르세요. **알림창에 오늘 걸음 표시**를 켜면 앱을 열지 않고도 걸음 수를 확인할 수 있습니다.

## 음식 기록

| 입력 방법 | 사용 방법 |
| --- | --- |
| 이름 검색 | 음식명으로 검색하고 자연식품·배달 음식·완제품이나 편의점으로 결과를 좁힙니다. |
| 음식 카메라 | 음식 한 가지를 화면 가운데에 맞추고 추천 후보에서 실제 음식과 섭취량을 선택합니다. |
| 영양표 촬영 | 탄수화물·단백질·지방이 함께 보이게 찍습니다. 세 값을 확인하고 비율이 비슷한 음식 중 하나를 골라 먹은 양을 입력합니다. 사진 없이 **탄단지로 찾기**도 가능합니다. |
| 바코드 | 바코드를 비추거나 숫자를 입력합니다. 미등록 제품은 영양표를 촬영해 연결하면 다음에 같은 번호로 불러올 수 있습니다. |

**영양표에 적힌 기준량과 실제 먹은 양을 구분하세요.** 예를 들어 100g당 250kcal인 제품을 60g 먹었다면 기록되는 열량은 150kcal입니다. 읽히지 않은 성분은 빈칸으로 남기거나 유사 식품으로 보완할 수 있습니다. 보완한 값은 추정치로 표시됩니다.

### 데이터 출처와 저장 방식

- **식약처 식품영양성분DB** · 2026년 11월 25일 자료 358,532건을 Supabase에서 검색합니다. 새 설치에는 23,694건이 들어 있으며, 검색한 식품은 기기에 저장해 오프라인에서도 조회합니다. 기존 설치의 전체 DB는 유지합니다.
- **카메라** · Android 기기에서 CameraX로 촬영하고 SigLIP 2로 음식 200종을 분류합니다. 한국어 영양표는 PaddleOCR과 ML Kit로 교차 확인하고 바코드는 ZXing으로 읽습니다. 사진과 OCR 원문은 서버로 보내지 않습니다.
- **제품 조회** · 기기에 저장한 제품을 먼저 찾습니다. 새 제품은 바코드 번호로 Supabase를 통해 [Open Food Facts](https://world.openfoodfacts.org/)와 [USDA FoodData Central](https://fdc.nal.usda.gov/)을 순서대로 조회합니다.
- **개인 기록** · 운동과 식단은 기기의 SQLite에 저장합니다. 운동 기록의 원격 동기화에는 별도 Supabase 설정과 로그인 세션이 필요합니다. [기록 공유](docs/activity_export.md)에서는 공유할 기간과 항목을 선택할 수 있습니다.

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

디버그 APK는 `flutter build apk --debug`로 생성하며 결과는 `build/app/outputs/flutter-apk/app-debug.apk`에 저장됩니다. 현재 [Android 빌드 설정](android/app/build.gradle.kts)은 릴리스에도 디버그 서명을 사용하므로 스토어 배포 전에 서명 설정을 변경해야 합니다.

## 서버 설정

기본 빌드는 저장소에 설정된 공개 식품 검색 서비스를 사용합니다. 다른 서버를 연결할 때는 [앱 설정](lib/core/config/app_config.dart)의 값을 `flutter run --dart-define=이름=값`으로 지정합니다.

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

저장소 루트에서 실행합니다. 바코드 변환 테스트는 TypeScript 파일을 직접 읽을 수 있는 Node.js 환경에서 실행합니다.

```sh
flutter analyze
flutter test
node --test supabase/functions/products/product.test.mjs
```

실제 Supabase 검색 결과를 선택하고 섭취량에 따른 열량 계산과 저장까지 확인하려면 다음 테스트를 별도로 실행합니다. 검색은 네트워크를 사용하고 식단은 테스트용 메모리에만 저장합니다.

```sh
flutter test --dart-define=LIVE_FOOD_API=true test/features/nutrition/presentation/food_search_live_test.dart
```
