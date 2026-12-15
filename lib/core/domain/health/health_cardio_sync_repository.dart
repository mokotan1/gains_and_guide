import 'health_cardio_sync_result.dart';

/// Apple Health / Health Connect에서 유산소·심박 데이터를 읽어 로컬 DB에 반영한다.
abstract class HealthCardioSyncRepository {
  /// 최근 [lookbackDays]일 구간의 유산소 워크아웃을 가져와 `cardio_history`에 저장한다.
  /// 조회 결과가 비어 있으면 기존 기록을 보존하고, 아니면 기간 내 `source=health` 행을 교체한다.
  Future<HealthCardioSyncResult> syncCardioFromHealth({
    required String userId,
    int lookbackDays = 7,
    bool requestPermissions = false,
  });
}
