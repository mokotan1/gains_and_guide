# Google Play 출시 계정 준비

2026-12-17 · 대한민국에서 개발자 계정과 사업자 등록 없이 시작하는 경우

## 계정 구성 제안

| 용도 | 담당 계정과 공개 범위 |
| --- | --- |
| Play Console 소유자 | 본인이 장기간 관리할 개발 전용 Google 계정. 2단계 인증과 복구 수단을 설정하고 비밀번호는 공유하지 않는다. |
| 개발자 표시 이름 | `Gains & Guide`를 우선 검토한다. 실제 등록 가능 여부는 미확인이다. |
| 공개 문의처 | 소유자 로그인 주소와 분리한 앱 지원용 메일과 인증 가능한 전화번호를 준비한다. |
| Supabase | 현재 본인 계정이 소유하는 `Gains & Guide` 조직을 유지한다. Google Play의 조직 인증과는 별개다. |
| 앱 사용자 | 회원가입 없이 사용한다. Play Console 계정과 사용자 기록은 연결하지 않는다. |

## 결제 전에 확인할 사항

[Play Console 요구사항 1.2](https://support.google.com/googleplay/android-developer/answer/10788890?hl=ko)는 건강 앱에 조직 등록을 요구하며 의료·인간 대상 연구 앱을 예로 든다. [건강 앱 분류](https://support.google.com/googleplay/android-developer/answer/13996367?hl=ko)에는 운동과 영양 추적도 포함된다. 이 앱의 개인 계정 허용 여부는 [Google Play 개발자 지원](https://support.google.com/googleplay/android-developer/gethelp?hl=ko)에 먼저 확인한다. [신규 등록비](https://support.google.com/googleplay/android-developer/answer/6112435?hl=ko)는 미화 25달러로 한 번 부과된다.

### 문의 초안

> 한국에서 사업자 등록 없이 혼자 개발하는 개인입니다. 앱은 근력 운동, 러닝, 식단, 체중을 기록하고 사용자가 허용하면 Health Connect 데이터를 읽습니다. 질병 진단·치료나 인간 대상 연구를 제공하지 않습니다. 건강 앱 선언에서 운동·영양 기능을 신고할 예정입니다. 이 범위로 개인 개발자 계정에서 출시할 수 있나요? 조직 계정이 필수라면 한국의 개인 개발자가 충족해야 하는 인증 요건을 알려주세요.

## 답변에 따른 등록 순서

- **개인 허용 시** 본인의 법적 이름과 주소로 결제 프로필을 인증한다. 법적 이름·국가·개발자 이메일이 공개되며 수익화하면 전체 주소도 표시된다. [한국 개인 개발자 전화번호 인증](https://support.google.com/googleplay/android-developer/answer/10841920?hl=ko)과 실제 Android 기기 인증을 준비한다. [신규 개인 계정](https://support.google.com/googleplay/android-developer/answer/14151465?hl=ko)은 테스터 12명 이상이 14일 연속 비공개 테스트 참여를 유지한 뒤 프로덕션 접근을 신청한다.
- **조직 필수 시** 실제 조직의 등록과 인증을 준비한다. [조직 계정 요건](https://support.google.com/googleplay/android-developer/answer/13628312?hl=ko)에 맞춰 D‑U‑N‑S 번호, 조직명·주소, 웹사이트, 전화번호와 공개 연락처를 준비한다. Supabase 조직 이름만으로 등록하지 않는다.

## 첫 업로드 전

[Android 출시 점검표](android_launch_review.md)를 따른다. 현재 `com.example.gains_and_guide`와 디버그 서명은 테스트용이다. 정식 앱 ID 후보는 `com.gainsandguide.app`이다. 사용 가능 여부, 기존 기기 기록 이전 방법, 업로드 키와 Play 앱 서명, 건강 앱 선언 및 개인정보처리방침을 확정한 뒤 AAB를 업로드한다.
