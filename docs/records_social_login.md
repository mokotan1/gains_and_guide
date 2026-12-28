# Gains & Guide 이메일 인증과 소셜 로그인

[개인 기록용](../infra/records/README.md) Supabase 프로젝트는 `gains-and-guide` (`ckueipwreznrmwiuuegk`)다. 웹과 Android가 같은 인증 프로젝트를 사용한다. 개발자 앱을 등록하고 각 제공자를 켜면 해당 버튼을 사용할 수 있다. 등록 전에는 기존 이메일과 비밀번호로 로그인할 수 있다.

## 먼저 복사할 주소

**Google·카카오·네이버 개발자 콘솔에 공통으로 등록할 콜백 주소**

```text
https://ckueipwreznrmwiuuegk.supabase.co/auth/v1/callback
```

마지막에 슬래시를 추가하지 않는다. 세 서비스가 인증 결과를 이 주소의 Supabase Auth로 돌려준다.

**Supabase 대시보드에 추가할 복귀 주소**

[개인 기록 프로젝트 → Authentication → URL Configuration](https://supabase.com/dashboard/project/ckueipwreznrmwiuuegk/auth/url-configuration)의 **Redirect URLs**에 다음 주소를 각각 추가한다. 기존에 허용한 주소는 유지한다. [Supabase 복귀 주소 안내](https://supabase.com/docs/guides/auth/redirect-urls)

| 구분 | 입력값 |
| --- | --- |
| 공개 웹 로그인 | `https://gains-and-guide.vercel.app/?records_login=1` |
| 이메일 인증 | `https://gains-and-guide.vercel.app/?records_confirm=1` |
| 비밀번호 재설정 | `https://gains-and-guide.vercel.app/?records_recovery=1` |
| 개인용 웹 실행 | `http://127.0.0.1:3000/?records_login=1` |
| Android 앱 | `com.gainsandguide.records://auth/callback` |

개인용 웹은 `pnpm dev:personal` 실행 후 [웹 프로필](http://127.0.0.1:3000/#profile)에서 시작한다. `#profile`은 화면 메뉴다. 복귀 주소에는 위 표의 쿼리까지 포함한다. `localhost`를 함께 쓴다면 `http://localhost:3000/?records_login=1`도 추가한다. 개인용 로컬 웹에서 이메일 인증을 시험할 경우에도 같은 경로의 `?records_confirm=1`과 `?records_recovery=1`을 각각 허용한다. Site URL은 기존 서비스와 이메일 인증에 영향을 줄 수 있어 일괄 변경하지 않는다.

## 이메일 로그인

[공개 웹 프로필](https://gains-and-guide.vercel.app/#profile) 또는 Android의 웹과 앱 연결에서 가입한 뒤 인증 메일의 링크를 열고 로그인한다. 메일이 도착하지 않으면 이메일을 입력하고 인증 메일 재발송을 누른다. [발신 설정](https://supabase.com/docs/guides/auth/auth-smtp)과 허용된 수신자도 확인한다.

앱과 웹의 비밀번호 재설정은 [같은 웹 화면](https://gains-and-guide.vercel.app/?records_reset=1)을 연다. 메일을 요청한 브라우저에서 최신 링크를 열어야 한다. 복구용 일회성 PKCE 검증값만 브라우저의 로컬 저장소에 두며 1시간이 지나면 사용할 수 없다. 복구 세션은 기록 조회에 사용하지 않는다. 변경 후 앱과 웹에서 다시 로그인한다.

## 제공자 등록

**발급한 Client Secret은 해당 프로젝트의 [Sign In / Providers](https://supabase.com/dashboard/project/ckueipwreznrmwiuuegk/auth/providers)에만 입력한다.** 채팅, 소스 코드, 웹 공개 환경 변수, APK에 넣지 않는다. 개인용 빌드는 Android에서도 시스템 브라우저를 열어 같은 Supabase 콜백을 사용한다.

### 1. Google

1. [Google Auth Platform](https://console.cloud.google.com/auth/overview)에서 프로젝트를 선택하거나 만들고 앱 이름, 지원 이메일과 테스트 사용자를 설정한다. 기본 로그인 범위는 `openid`, `email`, `profile`이다.
2. [Clients](https://console.cloud.google.com/auth/clients) → **Create client** → **Web application**을 선택한다.
3. **Authorized JavaScript origins**에는 `https://gains-and-guide.vercel.app`과 `http://127.0.0.1:3000`을, **Authorized redirect URIs**에는 맨 위 공통 콜백 주소를 넣는다.
4. 발급된 Client ID와 Client Secret을 [Supabase Google 설정](https://supabase.com/dashboard/project/ckueipwreznrmwiuuegk/auth/providers?provider=Google)에 입력하고 활성화한다. 테스트 단계에서는 등록한 테스트 계정으로 확인한다. [Google 연결 공식 안내](https://supabase.com/docs/guides/auth/social-sign-in/auth-google)

### 2. 카카오

1. [카카오 디벨로퍼스](https://developers.kakao.com/console/app)에서 앱을 생성하고 **카카오 로그인**을 활성화한다.
2. 앱 설정의 플랫폼 키에서 **REST API 키**를 선택한다. **카카오 로그인 Redirect URI**에 공통 콜백 주소를 입력하고 **카카오 로그인 Client Secret**을 활성화한다.
3. 동의 항목에서 프로필 닉네임·사진 사용 설정을 확인한다. 카카오계정 이메일을 요청할 수 없는 경우 Supabase의 **Allow users without an email**을 켠다.
4. [Supabase Kakao 설정](https://supabase.com/dashboard/project/ckueipwreznrmwiuuegk/auth/providers?provider=Kakao)에서 Client ID에 REST API 키를, Client Secret에 카카오 로그인용 비밀키를 입력하고 활성화한다. [카카오 연결 공식 안내](https://supabase.com/docs/guides/auth/social-sign-in/auth-kakao)

### 3. 네이버

1. [NAVER Developers](https://developers.naver.com/apps/) → **애플리케이션 등록** → **네이버 로그인**을 선택한다. 웹 환경에 서비스 URL과 공통 Callback URL을 등록한다. 로컬 테스트 주소는 `http://127.0.0.1:3000`이고, 검수 시 실제 접속 가능한 서비스 주소를 준비한다. [애플리케이션 등록 안내](https://developers.naver.com/docs/common/openapiguide/appregister.md)
2. [Supabase Sign In / Providers](https://supabase.com/dashboard/project/ckueipwreznrmwiuuegk/auth/providers)에서 **New Provider → Auto-discovery (OIDC)**를 선택한다. [사용자 지정 제공자 안내](https://supabase.com/docs/guides/auth/custom-oauth-providers)
3. 아래 값을 사용해 생성하고 활성화한다. [네이버 공식 OIDC 정보](https://nid.naver.com/.well-known/openid-configuration)와 [네이버 로그인 개발 가이드](https://developers.naver.com/docs/login/devguide/devguide.md)를 기준으로 한다.

| 설정 | 값 |
| --- | --- |
| 표시 이름 | 네이버 |
| 전체 식별자 | `custom:naver` (화면에 `custom:`이 고정되어 있으면 `naver`만 입력) |
| Issuer URL | `https://nid.naver.com` |
| Client ID / Client Secret | 네이버 애플리케이션에서 발급한 값 |
| Scopes | `openid` |
| Allow users without an email | 사용 (`email_optional = true`) |
| Skip nonce check | 사용 안 함 |

네이버가 공개한 ID 토큰의 기본 항목에는 이메일이 없다. 이메일이 없는 계정도 프로필에 제공자와 계정 ID 앞부분을 표시한다. 별도 네이버 사용자 정보 조회 권한은 요청하지 않는다.

## 등록 후 확인 순서

- [ ] 웹에서 제공자 버튼을 누르고 동의를 마친 뒤 프로필에 계정이 표시되는지 확인한다.
- [ ] Android에서 **프로필 → 웹과 앱 연결**을 열고 웹과 같은 로그인 수단과 계정을 선택한다. 인증 중 앱이 종료되면 새로 시작한다.
- [ ] 한쪽에서 테스트 기록 한 건을 계정에 보내고 다른 쪽에서 같은 날짜를 비교한다. 자동 동기화를 켜면 새로 저장한 기록도 올라간다.
- [ ] 로그아웃, 로그인 취소, 재시도, 기존 이메일 로그인을 확인한다. 서로 다른 제공자로 로그인한 계정의 기록을 임의로 합치지 않는다.

미설정 안내가 계속되면 제공자 활성화와 프로젝트 ID를 확인한다. 인증 후 잘못된 화면이 열리면 공통 콜백과 복귀 주소를 각각 확인한다. 설정 오류를 공유할 때는 인증 코드·토큰·비밀키와 주소의 쿼리를 가린다.
