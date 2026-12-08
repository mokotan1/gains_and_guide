import '../../workout_review/domain/session_review.dart';

class ActivityExportOptions {
  final DateTime start, end;
  final bool includeNutrition;

  /// Stored set weights, including older rows without weight provenance.
  /// This selection is independent of sharing the current body profile.
  final bool includeRecordedWeights;

  /// Current body weight and muscle mass, separate from training records.
  final bool includeBodyProfile;
  final SessionReview? review;
  const ActivityExportOptions(
      {required this.start,
      required this.end,
      this.includeNutrition = true,
      this.includeRecordedWeights = true,
      this.includeBodyProfile = false,
      this.review});
}

class ActivityExportFile {
  final String name, mimeType, content;
  const ActivityExportFile(
      {required this.name, required this.mimeType, required this.content});
}

class ActivityExportDocument {
  final String title, summary, details;
  final int strengthSetCount, cardioRecordCount, foodRecordCount, planDayCount;
  final List<ActivityExportFile> files;
  ActivityExportDocument(
      {required this.title,
      required this.summary,
      required this.details,
      required this.strengthSetCount,
      required this.cardioRecordCount,
      required this.foodRecordCount,
      required this.planDayCount,
      required List<ActivityExportFile> files})
      : files = List.unmodifiable(files);
  bool get hasRecords =>
      strengthSetCount + cardioRecordCount + foodRecordCount > 0;
}
