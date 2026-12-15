import '../domain/daily_energy.dart';

String diaryStepsStatusLabel({
  required DiaryHealthDay? health,
  required bool loading,
  required bool failed,
  bool isFuture = false,
}) {
  if (isFuture) return '선택한 날짜가 아직 시작되지 않았어요.';
  if (loading) return '걸음 수를 불러오는 중이에요.';
  if (failed || health == null || health.stepsReadFailed) {
    return '걸음 수를 불러오지 못했어요.';
  }
  return switch (health.status) {
    DiaryHealthStatus.unsupported => '걸음 동기화는 Android 헬스 커넥트에서 지원해요.',
    DiaryHealthStatus.unavailable ||
    DiaryHealthStatus.updateRequired =>
      '헬스 커넥트를 설치하거나 업데이트해 주세요.',
    DiaryHealthStatus.ready =>
      health.stepsPermission ? '걸음 기록이 없어요.' : '걸음 읽기 권한이 필요해요.',
  };
}
