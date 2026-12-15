# Android 식단 카메라

식단에서 음식을 추가할 때 검색창의 카메라를 누른다. 검색 결과가 없을 때는 검색어를 식품 이름으로 이어서 영양표를 읽거나 직접 입력할 수 있다. 카메라 권한을 거절해도 직접 입력은 가능하다.

## 인식과 저장

- 음식 모드에는 식약처 DB 검색어에 연결한 후보 200종이 있다. 화면 중앙의 음식 한 가지를 SigLIP 2로 분류해 최대 세 후보를 제안한다. 후보를 누르면 선택이 고정되고 ‘다시 인식’을 누르면 촬영 중인 음식으로 돌아간다. ‘인식 가능한 음식’에서 목록을 검색해 직접 고를 수도 있다.
- 200종은 후보 개수다. 브랜드, 품종, 조리법, 중량은 사진으로 확정하지 않는다. 식약처 검색 결과에서 실제로 먹은 것에 맞는 항목과 섭취량을 직접 선택한다. 일부 식품은 완제품이 먼저 나오지 않도록 대표적인 조리 방식이나 품종으로 연결했다.
- 영양표 모드에서 글자를 눌러 초점을 맞춘 후 촬영한다. 목표 해상도는 4000×3000이고 실제 크기는 기기에 따라 달라진다. 가까운 곳에 초점을 맞출 수 있는 초광각 렌즈가 확인되면 근접 시 접사 배율을 요청한다. 접사 스위치를 직접 바꾸면 해당 촬영에서는 자동 전환을 멈춘다.
- 기기에서 PaddleOCR PP-OCRv5 모바일 모델로 글자 영역을 찾고 한국어와 숫자를 읽는다. 원본의 글자 위치로 표의 행과 열을 복원한다. 영양표 위치를 찾으면 그 주변을 확대하고 명암을 보정한 뒤 다시 읽는다. 병·캔 곡면 보정을 켜면 가로 방향 압축도 보정한다. 표 위치를 잡지 못하면 전체 사진을 보정한다.
- 반사나 흐림 안내는 촬영한 사진의 밝기와 글자 경계를 분석해 표시한다. 두 판독 결과에서 값이 충돌하거나 일부 성분이 빠질 수 있다. 제품명, 기준량, 열량과 각 성분을 확인하고 먹은 양을 조정한 뒤 저장한다. 카메라 프레임과 OCR 원문은 식단에 저장하거나 서버로 보내지 않는다.
- 유사 식품은 g 또는 ml 단위가 일치할 때만 찾는다. 같은 단위 100당 열량이 가까운 후보를 최대 512개 조회하고 측정된 탄수화물·단백질·지방·당류·나트륨 중 하나 이상과 비교한다. 최대 3개 중 직접 고르면 빈칸에만 추정치와 출처가 들어간다. 열량과 표시된 0은 유지한다. 알레르기나 원재료 확인에는 사용하지 않는다.

## 모델과 테스트

PaddlePaddle 공식 [탐지](https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_det_onnx) 및 [한국어 인식](https://huggingface.co/PaddlePaddle/korean_PP-OCRv5_mobile_rec_onnx) 모델은 Apache-2.0으로 공개됐다. 배포본에 포함한 [라이선스](../android/app/src/main/assets/ocr/LICENSE-2.0.txt)와 [사용 파일·리비전·SHA-256·문자표 변환 기록](../android/app/src/main/assets/ocr/NOTICE.txt)을 참조한다. 기존 ONNX Runtime을 사용한다.

확장 분류는 [SigLIP 2 ONNX](https://huggingface.co/onnx-community/siglip2-base-patch16-224-ONNX) 이미지 모델(Q4, Apache-2.0)과 사전 계산한 768차원 한·영 음식 설명 벡터를 사용한다. 입력은 RGB 224×224다. 배경 27종과도 비교해 음식과 차이가 적은 경우 추천하지 않는다. 모든 추론은 기기 안에서 수행한다.

[음식 목록](../android/app/src/main/assets/food/dishes.txt)의 각 행은 `표시 이름|영어 설명|식약처 검색어(선택)`이다. 변경한 경우 [출처 파일](../android/app/src/main/assets/food/NOTICE-siglip2.txt)의 고정 리비전에서 `onnx/vision_model_q4.onnx`, `onnx/text_model_int8.onnx`, `tokenizer.json`을 받아 파일명 그대로 `build/dish/` 아래 둔다. 저장소 루트에서 `python scripts/build_dish_vectors.py`를 실행하면 모델 해시와 DB 검색 결과 유무, 검색어 중복을 검사하고 분류용 벡터와 이미지 모델을 갱신한다. 텍스트 모델과 검증 사진은 앱에 들어가지 않는다.

바코드는 [ZXing Core 3.5.3](https://github.com/zxing/zxing)으로 EAN-8, EAN-13, UPC-A를 기기에서 읽는다. 바코드 입력도 가능하다. 카메라 프레임은 기기에서 처리하고 번호만 Supabase products 함수로 보낸다. 공개 데이터 제공자는 [Open Food Facts](https://world.openfoodfacts.org/) ([ODbL](https://opendatacommons.org/licenses/odbl/1-0/)) 및 [USDA FoodData Central](https://fdc.nal.usda.gov/)이다. 외부 제품을 식약처 테이블에 합치지 않는다. 제품 분량과 수치를 확인한 뒤 사용한다. 미등록 제품은 영양표를 촬영하거나 직접 입력할 수 있다. 확인한 제품은 사용자별로 이 기기에 저장하고, 바코드 없이 저장한 영양표도 최근 20개까지 식단에서 다시 불러온다.

- [검색 DB와 배포 절차](food_catalog.md)
- Flutter 회귀 테스트는 `flutter test test/features/nutrition`으로 실행한다.
- Android 기기 테스트는 FoodCameraTest를 실행한다. 실제 카메라 대신 합성 바코드, 영양표와 테스트 APK의 공개 샘플 사진을 사용한다.
