# Gains & Guide 이메일 인증과 소셜 로그인

[개인 기록용](../infra/records/README.md) Supabase 프로젝트는 `gains-and-guide` (`ckueipwreznrmwiuuegk`)다. 웹과 Android가 같은 인증 프로젝트를 사용한다. 운영자 확인에 따르면 Google, Kakao, `custom:naver` OIDC가 활성화되어 있고 카카오와 네이버는 이메일 없는 로그인을 허용한다. 운영자가 아래 Site URL과 복귀 주소 7개를 저장했다. 로컬 개인용 웹에서 실제 Supabase Auth의 공개 설정 조회가 성공했고 Google·카카오 활성화와 버튼 3개 표시를 확인했다. 네이버는 공개 설정에 없었다. 원격 대시보드 내용과 실제 계정 로그인은 별도로 검증하지 않았다.

웹과 앱은 같은 Supabase 프로젝트에서 발급한 사용자 ID로 기록을 구분한다. 이메일이 없으면 공급자 이름과 사용자 ID 앞 8자를 표시한다. 이 표시는 식별 보조용이다. Supabase는 [같은 이메일의 인증 수단을 연결할 수 있다](https://supabase.com/docs/guides/auth/auth-identity-linking). 이메일 없는 카카오·네이버 로그인이 기존 이메일 계정의 기록에 연결된다고 가정하지 않는다. 앱과 웹에서 처음에는 반드시 같은 공급자와 같은 계정을 선택한다.

## URL Configuration 대조표

**Google·카카오·네이버 개발자 콘솔에 공통으로 등록할 콜백 주소**

```text
https://ckueipwreznrmwiuuegk.supabase.co/auth/v1/callback
```

마지막에 슬래시를 추가하지 않는다. 세 서비스가 인증 결과를 이 주소의 Supabase Auth로 돌려준다.

**Supabase 대시보드에 추가할 복귀 주소**

[개인 기록 프로젝트 → Authentication → URL Configuration](https://supabase.com/dashboard/project/ckueipwreznrmwiuuegk/auth/url-configuration)에서 **Site URL**은 `https://gains-and-guide.vercel.app`이다. **Redirect URLs**에 아래 일곱 주소를 각각 등록한다. 다른 연동의 허용 주소는 유지한다. [허용되지 않은 복귀 주소는 다른 기본 주소로 돌아갈 수 있다](https://supabase.com/docs/guides/auth/redirect-urls).

| 구분 | 입력값 |
| --- | --- |
| 공개 웹 로그인 | `https://gains-and-guide.vercel.app/?records_login=1` |
| 이메일 인증 | `https://gains-and-guide.vercel.app/?records_confirm=1` |
| 비밀번호 재설정 | `https://gains-and-guide.vercel.app/?records_recovery=1` |
| 로컬 소셜 로그인 | `http://127.0.0.1:3000/?records_login=1` |
| 로컬 이메일 인증 | `http://127.0.0.1:3000/?records_confirm=1` |
| 로컬 비밀번호 재설정 | `http://127.0.0.1:3000/?records_recovery=1` |
| Android 앱 | `com.gainsandguide.records://auth/callback` |

개인용 웹은 `apps/web`에서 `pnpm dev:personal` 또는 `npm run dev:personal`로 실행한다. [로컬 프로필](http://127.0.0.1:3000/#profile)에서 시작한다. `localhost`와 `127.0.0.1`은 별도 출처다. `#profile`, `?records_reset=1`은 화면 이동용이고 3217은 격리 테스트 포트이므로 복귀 주소에 넣지 않는다. 웹은 현재 출처에서 인증을 시작하고 같은 브라우저 탭으로 돌아온다. Android는 소셜 로그인에만 위 커스텀 스킴을 사용하고 이메일 인증과 비밀번호 재설정은 공개 웹을 사용한다. iOS 복귀는 여기서 검증하지 않았다.

## 이메일 로그인

[공개 웹 프로필](https://gains-and-guide.vercel.app/#profile) 또는 Android의 웹과 앱 연결에서 가입한 뒤 인증 메일의 링크를 열고 로그인한다. 메일이 도착하지 않으면 이메일을 입력하고 인증 메일 재발송을 누른다. [발신 설정](https://supabase.com/docs/guides/auth/auth-smtp)과 허용된 수신자도 확인한다.

앱과 웹의 비밀번호 재설정은 [같은 웹 화면](https://gains-and-guide.vercel.app/?records_reset=1)을 연다. 메일을 요청한 브라우저에서 최신 링크를 열어야 한다. 복구용 일회성 PKCE 검증값만 브라우저의 로컬 저장소에 두며 1시간이 지나면 사용할 수 없다. 복구 세션은 기록 조회에 사용하지 않는다. 변경 후 앱과 웹에서 다시 로그인한다.

## 공급자별 설정과 공개 조건

이미 앱과 공급자를 등록한 상태다. 새 앱을 만들 필요가 없다. 아래는 [Supabase Sign In / Providers](https://supabase.com/dashboard/project/ckueipwreznrmwiuuegk/auth/providers)와 개발자 콘솔에서 설정을 대조할 때 쓰는 목록이다. 공급자 비밀값은 Supabase 서버 쪽에만 둔다. 클라이언트 코드, 공개 환경 변수, 채팅, 테스트 캡처에 넣지 않는다.

### Google

- [Google Auth Platform](https://console.cloud.google.com/auth/overview)의 웹 애플리케이션 유형 클라이언트와 Supabase의 Google 공급자가 같은 등록을 가리켜야 한다. 승인된 리디렉션 URI는 위 공통 콜백이다. 승인된 JavaScript 원본을 설정할 때는 공개 웹과 로컬 웹의 출처만 사용한다. [Supabase Google 설정](https://supabase.com/docs/guides/auth/social-sign-in/auth-google)
- 현재 Testing 상태이며 운영자가 Cloud 소유자를 테스트 사용자로 추가했다. 이 계정으로 먼저 확인한다. 요청 권한은 기본 로그인용 `openid`, `userinfo.email`, `userinfo.profile` 범위로 제한한다.
- [Google의 Testing 정책](https://support.google.com/cloud/answer/15549945?hl=en)에 따르면 기본 신원 범위만 요청할 때는 명단 등록 의무와 7일 승인 만료에 예외가 있다. 추가 권한을 요청하면 테스트 사용자 최대 100명 및 7일 만료 규칙이 적용될 수 있다. Google의 승인 만료와 Supabase 앱 세션 만료는 구분한다. 정식 공개 전 Audience와 In production 전환, 브랜드·도메인·개인정보처리방침 및 추가 권한에 따른 검증 요건을 확인한다.

### 카카오

- [카카오 디벨로퍼스](https://developers.kakao.com/console/app)의 카카오 로그인 활성화, REST API 키의 카카오 로그인 Redirect URI, 카카오 로그인용 Client Secret 활성화 여부를 확인한다. Supabase의 Client ID는 REST API 키에 대응한다. JavaScript 키나 네이티브 앱 키를 사용하지 않는다.
- 이메일 권한이 없으므로 `account_email`을 요구하지 않고 **Allow users without an email**을 켠다. 현재 요청하는 동의항목은 `profile_nickname`과 `profile_image` 두 가지다. 두 항목이 모두 사용 가능한지 확인한다. [Supabase Kakao 설정](https://supabase.com/docs/guides/auth/social-sign-in/auth-kakao)
- [Supabase Auth의 카카오 기본값](https://github.com/supabase/auth/blob/master/internal/api/provider/kakao.go)에 이메일이 포함돼 있다. `scopes`로 항목을 추가하는 대신 앱과 웹 모두 공급자 매개변수 `scope=profile_nickname,profile_image`를 사용한다. 로컬 GoTrue에서 리디렉션에 이 두 항목만 남는 것을 확인했다. [카카오 인가 요청](https://developers.kakao.com/docs/latest/ko/kakaologin/rest-api)
- [오류 코드](https://developers.kakao.com/docs/latest/ko/kakaologin/trouble-shooting) 중 KOE205는 미설정 동의항목, KOE006은 등록한 리디렉션 URI, KOE004는 로그인 활성화 여부를 먼저 확인한다. 이메일 수집이 필요해질 경우 비즈 앱 전환과 권한 심사 요건을 별도로 확인한다. 현재 로그인에는 이메일을 요구하지 않는다.

### 네이버

- [NAVER Developers](https://developers.naver.com/apps/)의 서비스 URL, 웹 환경과 공통 Callback URL을 확인한다. Supabase [Custom OAuth Provider](https://supabase.com/docs/guides/auth/custom-oauth-providers)는 **Auto-discovery (OIDC)**, 식별자 `custom:naver`, Issuer `https://nid.naver.com`, scope `openid`로 맞춘다. 이메일 없는 사용자를 허용하고 nonce 검사는 유지하며 PKCE를 켠다. [공식 OIDC 메타데이터](https://nid.naver.com/.well-known/openid-configuration)에 이메일 클레임은 없다.
- [공개 설정의 기본 공급자 목록](https://github.com/supabase/auth/blob/master/internal/api/settings.go)에 사용자 지정 공급자가 없을 수 있다. 개인용 프로젝트에서 정상적인 기본 설정 응답을 받고 네이버 항목만 누락되면 등록 상태를 근거로 버튼을 표시한다. 명시적인 비활성화는 존중한다. 설정 조회 실패 시 소셜 버튼은 숨기며 이메일 로그인은 유지한다. 버튼 노출만으로 OIDC 발급과 코드 교환 성공을 판단하지 않는다.
- 현재 개발 중이다. 애플리케이션 등록자 또는 멤버관리의 관리자·테스터로 확인한다. 일반 사용자 공개에는 [네이버 사전 검수](https://developers.naver.com/docs/login/verify/verify.md) 승인이 필요하다. 서비스 이름과 로고를 먼저 등록하고 로그인 진입, 정보 제공 동의, 가입·로그인 완료, 추가 제공 정보가 있으면 그 활용 화면을 준비한다. 별도 서비스 비밀번호를 요구하지 않는다. 공개 웹에 이번 변경이 반영되기 전에는 심사자가 볼 수 있는 화면과 실제 제출 자료가 일치하는지 확인한다.
- 기존 앱 아이콘 [play-icon.png](../assets/brand/play-icon.png)는 어두운 배경의 정사각형 PNG로 512×512, 18,851바이트다. [mark.png](../assets/brand/mark.png)는 투명 배경으로 512×512, 13,310바이트다. 둘 다 500KB 이하지만 권장 140×140과 크기가 다르다. [앱에서 생성한 144×144 아이콘](../android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png)도 있다. 등록용 로컬 사본은 `outputs/brand/gains-guide-naver-140.png`다. 배경이 있는 원본을 비율 그대로 축소한 140×140 PNG이며 6,986바이트다. 이 파일은 Git 추적 대상에서 제외된다.

## 실제 계정으로 확인할 순서

1. [로컬 프로필](http://127.0.0.1:3000/#profile)에서 본인이 통제하는 테스트 계정으로 하나씩 진행한다. 개인용 빌드는 실제 Supabase에 연결되며 최초 로그인은 실제 Auth 사용자를 생성할 수 있다. 로그인 후 기존 계정 기록을 조회할 수 있다. 자동 동기화와 수동 전송은 켜지 않는다.
2. 공급자 버튼을 누르고 해당 서비스의 공식 도메인에서 계정을 선택한다. 동의를 취소해 로그인 화면으로 돌아오는지 확인한 뒤 다시 시작해 동의한다. 웹은 같은 탭에서 완료한다. 복귀 시 주소에 코드가 남지 않고 `/#profile`에서 계정 표시와 로그아웃 버튼이 보여야 한다. 이전 탭의 링크를 복사하거나 재사용하지 않는다.
3. Google은 추가한 소유자 계정, 카카오는 이메일 제공 없이, 네이버는 개발자·테스터 계정으로 확인한다. 이메일 없는 계정은 공급자와 ID 앞 8자 표시를 확인한다. 계정별로 로그아웃하고 다음 공급자를 시험한다. 로그아웃하면 계정에서 조회한 자료는 숨겨지고 기기 자체에 저장한 자료는 남는다. 같은 탭에서 새로고침해도 계정과 로그아웃 버튼이 유지되고 로그아웃 후 다시 새로고침하면 로그인 폼이 나타나는지 확인한다. 웹은 이 탭의 `sessionStorage`에서 Supabase 세션을 복원한다. 저장소 차단, 브라우저 데이터 삭제, 세션 갱신 거절 시 다시 로그인이 필요할 수 있다. 브라우저가 탭을 복원하거나 복제할 수 있으므로 사용 후에는 직접 로그아웃한다.
4. Android는 이 변경을 포함한 개인용 빌드에서 **프로필 → 웹과 앱 연결**을 열고 같은 공급자·같은 계정으로 로그인한다. 시스템 브라우저에서 앱 복귀를 허용하고 표시된 계정을 확인한다. 인증 중 앱 프로세스가 종료되면 새로 시작한다. 계정이 다르면 전송하지 않는다. 로그인만 확인하려면 기존 기록 전송을 선택하지 않는다.
5. `bad_oauth_state`는 공급자가 돌려준 상태값을 서버에서 처리할 수 없는 경우다. 이 오류만으로 시간 초과를 확정하지 않는다. 인증 대기 중이면 기존 콜백을 재사용하지 말고 같은 탭의 프로필에서 새로 시작한다. 웹의 로그인 시도 유효 시간 10분은 인증 성공 후 복원하는 세션의 수명과 별개다. [Supabase 오류 코드](https://supabase.com/docs/guides/auth/debugging/error-codes)를 참고한다.
6. 문제가 생기면 재현한 화면, 공급자 이름, 시각과 오류 코드만 남긴다. 전체 URL, 쿼리, 세션, 메일 주소, 공급자 비밀값은 공유하지 않는다.

## 로컬 회귀 테스트

기본 로컬 모드에서는 소셜 로그인을 노출하지 않는다. 다음 웹 테스트는 개인용 빌드를 별도의 로컬 포트에서 열고 Playwright가 모든 외부 요청을 가로채 합성 응답을 돌려준다. 실계정으로 로그인하지 않는다. 기존 Next 서버가 실행 중이라면 재빌드할 때 정적 파일이 바뀔 수 있으므로 별도 작업 복사본에서 실행하거나 테스트 후 해당 서버를 다시 시작한다.

```powershell
# 저장소 루트
flutter test --no-pub --dart-define=RECORDS_TARGET=personal test/features/records
Set-Location apps/web
node node_modules/vitest/vitest.mjs run
npm.cmd run build:personal
$env:TEST_MOCK_SOCIAL = '1'
$env:PLAYWRIGHT_CHANNEL = 'chrome'
node node_modules/@playwright/test/cli.js test social-login.spec.ts --workers=2
```

테스트는 실제 서비스의 권한 승인, 이메일 없는 실사용자 생성, 네이버 토큰 발급·검증, Android 실기기 복귀, 출시 심사를 대신하지 않는다.
