# 식품 바코드 오프라인 조회

[조회 파일](../../outputs/barcode-viewer.html) 하나를 Chrome 또는 Edge에서 연다. 휴대폰에서도 이 파일을 복사해 브라우저로 연다. 최근 조회와 계산 목록은 메모리에만 남는다. 실시간 서버 상태 확인이나 앱 기록 변경에는 사용하지 않는다.

## 다시 만들기

저장소 루트에서 실행한다. 원본은 `build/c005-work`의 매핑 및 C005 압축 자료, `build/c005-repair/additions.jsonl`, `build/barcode-enrich/details.jsonl`, `build/mfds-public.sqlite`, `supabase/functions/products/reviews.json`이다. 빌드 시 네트워크나 인증키가 필요하지 않다. 사진 인식용 ZXing 압축 파일이 없는 환경에서만 먼저 다음 두 줄을 실행한다.

```powershell
New-Item -ItemType Directory -Force build/barcode-viewer-deps
npm.cmd pack @zxing/library@0.21.3 --ignore-scripts --pack-destination build/barcode-viewer-deps
```

```powershell
python -X utf8 -B scripts/build_barcode_viewer.py
node scripts/barcode_viewer/verify.cjs
```

현재 고정 자료의 전체·확정·이름 차이·복수 후보 건수를 빌드 시 확인한다. 새 자료를 사용하면 변경된 집계와 예시를 검증한 뒤 갱신한다. 영양값 검토 표시는 기존 `check_nutrition` 검산 기준을 사용한다. 포장 표기와 대조가 필요한 항목이며 원본 값은 그대로 둔다.

검증은 기존 웹 프로젝트 Playwright와 Chrome을 사용한다. 1366px과 360px에서 로컬 파일을 오프라인으로 열고 입력·사진·후보 전환·영양 계산·새로고침·외부 요청 여부를 확인한다. 화면은 `build/barcode-viewer-qa`에 남긴다.
