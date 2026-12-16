import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/database/database_helper.dart';
import '../domain/session_review.dart';

/// Evaluations are archived by account and date, independently of raw history.
class SessionReviewRepository {
  const SessionReviewRepository({DatabaseHelper? database})
      : _database = database;

  final DatabaseHelper? _database;
  DatabaseHelper get _db => _database ?? DatabaseHelper.instance;

  String _key(String userId) {
    if (userId.trim().isEmpty) throw ArgumentError.value(userId, 'userId');
    return 'session_review_v1_${Uri.encodeComponent(userId)}';
  }

  Future<SessionReview?> _legacy(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_key(userId));
    if (value == null) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
        return null;
      }
      final review = decoded['review'];
      if (review is! Map<String, dynamic>) return null;
      return SessionReview.fromJson(review);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  SessionReview? _decode(String? value) {
    if (value == null) return null;
    try {
      return SessionReview.fromJson(jsonDecode(value) as Map<String, dynamic>);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  Future<void> _migrateLegacy(String userId) async {
    _key(userId); // Validate before querying the database.
    final review = await _legacy(userId);
    if (review == null) return;
    // A newer archive for the same day takes precedence over the old cache.
    if (await _db.getSessionReview(userId, review.date) == null) {
      await _db.saveSessionReview(
          userId, review.date, jsonEncode(review.toJson()));
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(userId));
  }

  Future<SessionReview?> loadLatest(String userId) async {
    await _migrateLegacy(userId);
    return _decode(await _db.getLatestSessionReview(userId));
  }

  Future<SessionReview?> loadForDate(String userId, String date) async {
    await _migrateLegacy(userId);
    final review = _decode(await _db.getSessionReview(userId, date));
    return review?.date == date ? review : null;
  }

  Future<List<SessionReview>> loadThrough(String userId, String end,
      {int? limit = 90}) async {
    await _migrateLegacy(userId);
    final db = await _db.database;
    final rows = await db.query(
      'workout_session_reviews',
      columns: ['date', 'review_json'],
      where: 'user_id = ? AND date <= ?',
      whereArgs: [userId, end],
      orderBy: 'date DESC',
      limit: limit,
    );
    return [
      for (final row in rows)
        if (_decode(row['review_json'] as String?)
            case final SessionReview review)
          if (review.date == row['date']) review,
    ];
  }

  Future<void> save(String userId, SessionReview review) async {
    _key(userId);
    await _db.saveSessionReview(
        userId, review.date, jsonEncode(review.toJson()));
  }
}
