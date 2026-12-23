# 개인 기록 DB와 일별 지표 v1

웹은 [요청 스키마](../shared/api-contracts/record-metrics-v1.schema.json)와 [합성 예시](../shared/fixtures/record-metrics-v1.json)를 사용한다. 예시 2개는 같은 날짜의 생성과 수정 순서다. 실제 기록, 기기 사용자 ID, 인증 정보는 예시에 넣지 않는다.

## Android

[DB 열기](../lib/core/database/database_helper.dart)에서 기존 SQLite v31에 [추가 테이블과 뷰](../lib/core/database/record_metrics.dart)를 트랜잭션으로 설치한다. 기존 빌드에서 열 수 있도록 사용자 버전은 유지한다.

| 저장 위치 | 의미 |
|---|---|
| daily_metrics | 사용자와 현지 날짜별 수동 기록. `RecordMetrics.saveDay`가 버전을 확인하고 교체한다. 식사를 추가·수정·삭제하면 영향받은 날짜의 완료 표시는 미확인으로 바뀐다. |
| daily_activity | 건강 데이터 조회에 성공하면 일자별 기기 걸음 수, 걸음 출처, 활동 및 총 소모 열량을 저장한다. 기기가 제공한 값만 기록한다. 오늘의 예상 소모량과 앱의 추가 운동 추정량은 넣지 않는다. |
| set_timing | 운동 이력의 행 ID에 안정적인 세트 UUID를 연결한다. 사용자 식별이 가능한 행에만 발급한다. 새 세트는 확인 시각을 기록하고 완료 취소 시 초기화한다. 예전 기록의 실제 시작·종료와 휴식 시간은 추론하지 않는다. |
| food_nutrient_recovery | 영양 스냅샷이 비어 있는 식약처 항목의 보완본. 코드, 이름, 단위, 기준량, 열량과 기존 제조사 정보가 일치해야 한다. 카탈로그 기준일과 추정치 표식을 보존한다. |
| resolved_food_entries | 원본을 우선하고 없을 때 보완본을 제공한다. 합산에는 `effective_nutrients_json`을 사용한다. 원본의 섭취량을 기준량으로 나눠 곱한다. |
| review_walking_distance | 병합되지 않은 건강 연동 걷기 중 환산 속도가 시속 10km 이상인 항목. 확인을 위한 필터이며 기록을 삭제하거나 거리를 임의로 나누지 않는다. |

기존 체중 기록은 공복 여부를 알 수 없다. 공복 체중에 복제하지 않는다. `body_composition_measurements`의 체지방률은 `kind=bodyFatPercent`인 경우에만 해당 값으로 해석한다. 열량과 탄단지가 불일치하는 직접 입력값은 원래 영양표 없이 덮어쓰지 않는다.

일별 수동 입력 화면, 백그라운드 수집, 계정 연결 및 서버 전송은 이번 DB 변경 범위에 포함되지 않는다. 날짜를 조회했을 때만 활동 자료를 저장하므로 빈 날짜를 0으로 채우지 않는다. 계정 전환 시 기기 건강 데이터는 해당 사용자에게 연결해도 되는 기기에서만 사용한다.

## 웹용 PostgreSQL

[개인 DB 마이그레이션](../infra/records/supabase/migrations/20261223090000_record_metrics.sql)은 별도 개인 프로젝트 전용이다. 기존 식품 프로젝트의 마이그레이션 경로와 분리한다. API 노출 목록에는 `api`만 둔다. 기기의 로컬 사용자 ID를 Auth UUID로 자동 변환하지 않는다. 이 버전은 운동·음식 본문과 분리된 보조 지표만 저장한다.

- `POST /rest/v1/rpc/save_metrics_v1`은 예시처럼 `p_input` 한 개를 받는다. 요청에는 인증된 소유자 필드를 넣지 않는다. 서버가 `auth.uid()`로 결정한다.
- `local_date`는 현지 달력 날짜, `tz`는 IANA 시간대다. UTC 오프셋만으로 지역을 추론하지 않는다. 날짜별 전체 교체이므로 수정 전에 기존 지표와 세트 시각을 병합해야 한다. 빈 `sets`는 그날의 타이밍 목록을 비운다. 누락 또는 null은 미기록, 0은 명시한 값이다.
- `request_id`는 한 저장 작업의 UUID다. 재전송은 같은 ID와 본문을 사용한다. 생성 시 `expected_version=0`, 변경은 서버가 마지막으로 반환한 버전을 사용한다. 기기 DB의 버전과 독립적이다. 성공 결과는 `{local_date, version, replayed}`다. 동일 요청 재전송에는 최초 저장 버전을 반환한다. 같은 ID의 다른 내용 또는 버전 충돌 시 HTTP 409를 처리하고 다시 읽는다.
- `POST /rest/v1/rpc/read_metrics_v1`에 `{"p_input":{"from":"2027-01-01","until":"2027-02-01"}}`을 보내면 시작일 포함, 종료일 제외 최대 31일을 조회한다. 날짜순으로 `{local_date,tz,metrics,sets,version}` 배열을 반환한다.
- `session_id`와 `set_id`는 웹 운동 본문과 동일한 UUID다. 기존 로컬 세션 ID가 UUID가 아니면 명시적인 이관 매핑이 생길 때까지 보내지 않는다. 세션·세트 원본 테이블이 추가되면 같은 소유자의 세트와 연결을 검증해야 한다. 현재는 일별 지표의 소유자와 날짜에만 외래 키를 둔다.

| 필드 | 단위와 의미 |
|---|---|
| fasting_weight_kg, body_fat_pct | 공복 체중 kg, 체지방률 % |
| sleep_minutes | 기상일에 귀속한 수면 시간(분) |
| food_complete | 사용자가 기록 완료를 확인하면 true, 미완료는 false, 미확인은 null |
| fatigue, soreness | 운동 전 피로와 근육통 각각 0~10. 0은 없음 |
| water_ml, caffeine_mg, alcohol_g | 물 mL, 카페인 mg, 순알코올 g |
| steps, active_kcal, total_kcal | 기기 일일 걸음, 활동 열량, 총 소모 열량. 활동량을 총량에 중복 가산하지 않는다. |
| observed_ms, day_closed | 관측 시점 UTC epoch 밀리초, 날짜 종료 후 읽은 자료인지 여부. 완전 수집을 보증하지 않는다. |
| started_ms, ended_ms, rest_seconds | 세트 시작과 완료 확인은 UTC epoch 밀리초, 실측 휴식은 초. 타이머 목표는 실측에 넣지 않는다. |

## 검증

저장소 루트에서 합성 사용자 2명으로 독립 실행한다. PGlite에서 Auth 사용자와 역할만 모의하고 실제 마이그레이션 SQL을 실행한다.

```powershell
npm install --prefix build/records-test --ignore-scripts --no-audit --no-fund @electric-sql/pglite@0.6.4 ajv@8.20.0 ajv-formats@3.0.1
node infra/records/supabase/tests/metrics.mjs
flutter test --no-pub test/core/record_metrics_test.dart
```

로컬 검증은 호스팅된 인증·PostgREST·동시 클라이언트 검증을 대신하지 않는다. 실제 배포 전 별도 스테이징에서 접근 권한과 동시 저장을 확인한다.
