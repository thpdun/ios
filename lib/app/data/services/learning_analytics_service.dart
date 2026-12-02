import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'auth_service.dart';

/// Pure, unit-testable SM-2 Spaced Repetition engine adjusted by
/// reaction time (`reactionTimeMs`) and learner confidence (`1..4`).
class AdaptiveSrsEngine {
  const AdaptiveSrsEngine._();

  static const int fastThresholdMs = 3000;
  static const int hesitantThresholdMs = 7000;

  /// Classifies a timestamp into 4 Vietnamese study windows:
  /// - `morning`: 05:00 – 11:59
  /// - `noon`: 12:00 – 14:59
  /// - `afternoon`: 15:00 – 18:59
  /// - `evening`: 19:00 – 04:59
  static String classifyTimeSlot(DateTime timestamp) {
    final h = timestamp.hour;
    if (h >= 5 && h <= 11) return 'morning';
    if (h >= 12 && h <= 14) return 'noon';
    if (h >= 15 && h <= 18) return 'afternoon';
    return 'evening';
  }

  static String timeSlotLabel(String slot) {
    switch (slot) {
      case 'morning':
        return 'Sáng';
      case 'noon':
        return 'Trưa';
      case 'afternoon':
        return 'Chiều';
      case 'evening':
        return 'Tối';
      default:
        return slot;
    }
  }

  /// Calculates the updated SM-2 schedule adjusted by response speed.
  ///
  /// [confidenceLevel]:
  /// - `1` = Quên (Again)
  /// - `2` = Khó (Hard)
  /// - `3` = Nhớ (Good)
  /// - `4` = Rất dễ (Easy)
  static AdaptiveSrsResult calculateNext({
    required double easeFactor,
    required int repetitions,
    required int intervalDays,
    required int confidenceLevel,
    required int reactionTimeMs,
    bool? explicitCorrect,
    DateTime? now,
  }) {
    final clampedConfidence = confidenceLevel.clamp(1, 4);
    final safeReaction = reactionTimeMs.clamp(0, 120000);
    final baseEase = easeFactor.clamp(1.3, 3.5);
    final baseReps = repetitions < 0 ? 0 : repetitions;
    final baseInterval = intervalDays < 1 ? 1 : intervalDays;

    // Map confidence (1..4) -> SM-2 quality (0..5)
    int quality;
    switch (clampedConfidence) {
      case 1:
        quality = 1;
        break;
      case 2:
        quality = 2;
        break;
      case 3:
        quality = 4;
        break;
      default:
        quality = 5;
        break;
    }

    if (explicitCorrect == false && quality > 2) {
      quality = 2;
    }

    // Reaction-time adjustment for positive recalls:
    // - Fast recall (<= 3s) reinforces fluent mastery (q -> 5)
    // - Slow / hesitant recall (> 7s) dampens quality (q -> 3) for closer review
    if (quality >= 4) {
      if (safeReaction > hesitantThresholdMs) {
        quality = 3;
      } else if (safeReaction <= fastThresholdMs && safeReaction > 0) {
        quality = 5;
      }
    }

    final isCorrect = explicitCorrect ?? (clampedConfidence >= 3);

    // Classic SM-2 ease-factor update formula
    final delta = 0.1 - (5 - quality) * (0.08 + (5 - quality) * 0.02);
    final newEase = double.parse(
      (baseEase + delta).clamp(1.3, 3.2).toStringAsFixed(2),
    );

    int newRepetitions;
    int newIntervalDays;

    if (quality < 3 || !isCorrect) {
      newRepetitions = 0;
      newIntervalDays = 1;
    } else {
      newRepetitions = baseReps + 1;
      if (newRepetitions == 1) {
        newIntervalDays = 1;
      } else if (newRepetitions == 2) {
        newIntervalDays = quality >= 5 ? 6 : 4;
      } else {
        newIntervalDays = (baseInterval * newEase).round().clamp(1, 180);
      }
    }

    final current = now ?? DateTime.now();
    final nextReviewAt = current.add(Duration(days: newIntervalDays));

    return AdaptiveSrsResult(
      isCorrect: isCorrect,
      qualityScore: quality,
      newEaseFactor: newEase,
      newRepetitions: newRepetitions,
      newIntervalDays: newIntervalDays,
      nextReviewAt: nextReviewAt,
    );
  }

  /// Computes a normalized Personal Difficulty Score in `[0, 100]`
  /// combining error rate (50%), response latency (25%), and ease penalty (25%).
  static double computePersonalDifficultyScore({
    required int correctCount,
    required int incorrectCount,
    required int avgReactionMs,
    required double easeFactor,
  }) {
    final total = correctCount + incorrectCount;
    final errorRate = total <= 0 ? 0.0 : incorrectCount / total;
    final slowFactor = ((avgReactionMs - 2000) / 8000.0).clamp(0.0, 1.0);
    final easePenalty = ((2.5 - easeFactor) / 1.2).clamp(0.0, 1.0);

    final score = (errorRate * 50.0) + (slowFactor * 25.0) + (easePenalty * 25.0);
    return double.parse(score.clamp(0.0, 100.0).toStringAsFixed(1));
  }
}

class AdaptiveSrsResult {
  const AdaptiveSrsResult({
    required this.isCorrect,
    required this.qualityScore,
    required this.newEaseFactor,
    required this.newRepetitions,
    required this.newIntervalDays,
    required this.nextReviewAt,
  });

  final bool isCorrect;
  final int qualityScore;
  final double newEaseFactor;
  final int newRepetitions;
  final int newIntervalDays;
  final DateTime nextReviewAt;
}

class DailyRetentionPoint {
  const DailyRetentionPoint({
    required this.dateKey,
    required this.label,
    required this.totalReviews,
    required this.correctReviews,
    required this.retentionRate,
    required this.avgReactionMs,
  });

  final String dateKey;
  final String label;
  final int totalReviews;
  final int correctReviews;
  final double retentionRate;
  final int avgReactionMs;
}

class TimeWindowStat {
  const TimeWindowStat({
    required this.slot,
    required this.label,
    required this.totalReviews,
    required this.retentionRate,
    required this.avgReactionMs,
  });

  final String slot;
  final String label;
  final int totalReviews;
  final double retentionRate;
  final int avgReactionMs;
}

class WordDifficultyItem {
  const WordDifficultyItem({
    required this.word,
    required this.meaningVi,
    required this.topicName,
    required this.easeFactor,
    required this.intervalDays,
    required this.correctCount,
    required this.incorrectCount,
    required this.avgReactionMs,
    required this.difficultyScore,
    required this.nextReviewAt,
  });

  final String word;
  final String meaningVi;
  final String topicName;
  final double easeFactor;
  final int intervalDays;
  final int correctCount;
  final int incorrectCount;
  final int avgReactionMs;
  final double difficultyScore;
  final DateTime nextReviewAt;

  bool get isDueNow => !nextReviewAt.isAfter(DateTime.now());
}

class PersonalAnalyticsSnapshot {
  const PersonalAnalyticsSnapshot({
    required this.totalReviews,
    required this.overallRetentionRate,
    required this.avgReactionMs,
    required this.dueWordsCount,
    required this.trackedWordsCount,
    required this.peakTimeSlotLabel,
    required this.dailyRetention,
    required this.timeWindows,
    required this.difficultWords,
    required this.pendingSyncCount,
  });

  final int totalReviews;
  final double overallRetentionRate;
  final int avgReactionMs;
  final int dueWordsCount;
  final int trackedWordsCount;
  final String peakTimeSlotLabel;
  final List<DailyRetentionPoint> dailyRetention;
  final List<TimeWindowStat> timeWindows;
  final List<WordDifficultyItem> difficultWords;
  final int pendingSyncCount;
}

class TopicAiQualityStat {
  const TopicAiQualityStat({
    required this.topic,
    required this.engine,
    required this.sampleCount,
    required this.avgAccuracyRating,
    required this.avgContextRating,
    required this.errorCount,
  });

  final String topic;
  final String engine;
  final int sampleCount;
  final double avgAccuracyRating;
  final double avgContextRating;
  final int errorCount;
}

class AiFeedbackRecord {
  const AiFeedbackRecord({
    required this.feedbackId,
    required this.userId,
    required this.detectionEngine,
    required this.modelName,
    required this.detectedWordsCount,
    required this.detectedWordsCsv,
    required this.primaryTopic,
    required this.accuracyRating,
    required this.contextRating,
    required this.errorCategory,
    required this.comment,
    required this.createdAt,
  });

  final String feedbackId;
  final String userId;
  final String detectionEngine;
  final String modelName;
  final int detectedWordsCount;
  final String detectedWordsCsv;
  final String primaryTopic;
  final int accuracyRating;
  final int contextRating;
  final String errorCategory;
  final String comment;
  final DateTime createdAt;
}

class AdminOverviewSnapshot {
  const AdminOverviewSnapshot({
    required this.isCloudSource,
    required this.totalUsers,
    required this.totalVocabCards,
    required this.totalReviewLogs,
    required this.avgRetentionRate,
    required this.avgReactionMs,
    required this.totalAiFeedbacks,
    required this.avgAiAccuracyRating,
    required this.avgAiContextRating,
    required this.topicAiStats,
    required this.errorBreakdown,
    required this.recentFeedbacks,
    required this.pendingLocalSyncCount,
  });

  final bool isCloudSource;
  final int totalUsers;
  final int totalVocabCards;
  final int totalReviewLogs;
  final double avgRetentionRate;
  final int avgReactionMs;
  final int totalAiFeedbacks;
  final double avgAiAccuracyRating;
  final double avgAiContextRating;
  final List<TopicAiQualityStat> topicAiStats;
  final Map<String, int> errorBreakdown;
  final List<AiFeedbackRecord> recentFeedbacks;
  final int pendingLocalSyncCount;
}

class SupabaseTestResult {
  const SupabaseTestResult({required this.ok, required this.message});

  final bool ok;
  final String message;
}

/// Offline-first relational analytics database (`sqflite`) with seamless
/// PostgreSQL cloud synchronization via Supabase REST API (`PostgREST`).
class LearningAnalyticsService {
  LearningAnalyticsService._();
  static final LearningAnalyticsService instance = LearningAnalyticsService._();

  static const String _buildTimeSupabaseUrl =
      String.fromEnvironment('SUPABASE_URL', defaultValue: '');
  static const String _buildTimeSupabaseKey =
      String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');

  static const String _storageKeyUrl = 'supabase_project_url';
  static const String _storageKeyAnon = 'supabase_anon_key';
  static const String _storageKeyAdminRole = 'is_admin_role_unlocked';

  static const String _dbName = 'snaplingua_analytics.db';
  static const int _dbVersion = 1;

  final Uuid _uuid = const Uuid();
  Database? _db;

  GetStorage? _safeBox() {
    try {
      return GetStorage();
    } catch (_) {
      return null;
    }
  }

  String get supabaseUrl {
    final stored = _safeBox()?.read<String>(_storageKeyUrl)?.trim() ?? '';
    final raw = stored.isNotEmpty ? stored : _buildTimeSupabaseUrl.trim();
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  String get supabaseAnonKey {
    final stored = _safeBox()?.read<String>(_storageKeyAnon)?.trim() ?? '';
    return stored.isNotEmpty ? stored : _buildTimeSupabaseKey.trim();
  }

  bool get hasUserSavedSupabase =>
      (_safeBox()?.read<String>(_storageKeyUrl)?.trim().isNotEmpty ?? false) &&
      (_safeBox()?.read<String>(_storageKeyAnon)?.trim().isNotEmpty ?? false);

  bool get isSupabaseConfigured =>
      supabaseUrl.startsWith('http') && supabaseAnonKey.isNotEmpty;

  bool get isAdminUnlocked =>
      _safeBox()?.read<bool>(_storageKeyAdminRole) ?? false;

  Future<void> setAdminUnlocked(bool unlocked) async {
    await _safeBox()?.write(_storageKeyAdminRole, unlocked);
  }

  Future<void> saveSupabaseConfig({
    required String url,
    required String anonKey,
  }) async {
    final box = _safeBox();
    if (box == null) return;
    final cleanUrl = url.trim();
    final cleanKey = anonKey.trim();
    if (cleanUrl.isEmpty || cleanKey.isEmpty) {
      await box.remove(_storageKeyUrl);
      await box.remove(_storageKeyAnon);
    } else {
      await box.write(_storageKeyUrl, cleanUrl);
      await box.write(_storageKeyAnon, cleanKey);
    }
  }

  String resolveCurrentUserId() {
    if (Get.isRegistered<AuthService>()) {
      final auth = AuthService.to;
      if (auth.isLoggedIn && auth.currentUserId.isNotEmpty) {
        return auth.currentUserId;
      }
    }
    return 'student_local';
  }

  String resolveCurrentUserEmail() {
    if (Get.isRegistered<AuthService>()) {
      final auth = AuthService.to;
      if (auth.isLoggedIn && auth.currentUserEmail.isNotEmpty) {
        return auth.currentUserEmail;
      }
    }
    return '';
  }

  String resolveCurrentUserName() {
    if (Get.isRegistered<AuthService>()) {
      final auth = AuthService.to;
      final displayName = auth.firebaseAuth.currentUser?.displayName?.trim();
      if (displayName != null && displayName.isNotEmpty) {
        return displayName;
      }
      if (auth.currentUserEmail.contains('@')) {
        return auth.currentUserEmail.split('@').first;
      }
    }
    return 'Sinh viên';
  }

  Future<Database> _getDb() async {
    if (_db != null && _db!.isOpen) return _db!;
    final dbDir = await getDatabasesPath();
    final path = '$dbDir/$_dbName';
    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS vocab_cards (
            card_id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL,
            word TEXT NOT NULL,
            phonetic TEXT DEFAULT '',
            meaning_vi TEXT NOT NULL,
            definition_en TEXT DEFAULT '',
            example_en TEXT DEFAULT '',
            topic_name TEXT NOT NULL DEFAULT 'Đồ vật',
            source_engine TEXT NOT NULL DEFAULT 'gemini',
            created_at TEXT NOT NULL,
            synced INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE IF NOT EXISTS word_memory_states (
            state_id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL,
            word TEXT NOT NULL,
            meaning_vi TEXT DEFAULT '',
            topic_name TEXT DEFAULT 'Đồ vật',
            ease_factor REAL NOT NULL DEFAULT 2.5,
            repetitions INTEGER NOT NULL DEFAULT 0,
            interval_days INTEGER NOT NULL DEFAULT 1,
            correct_count INTEGER NOT NULL DEFAULT 0,
            incorrect_count INTEGER NOT NULL DEFAULT 0,
            avg_reaction_ms INTEGER NOT NULL DEFAULT 0,
            difficulty_score REAL NOT NULL DEFAULT 0,
            next_review_at TEXT NOT NULL,
            last_reviewed_at TEXT NOT NULL,
            synced INTEGER NOT NULL DEFAULT 0,
            UNIQUE(user_id, word)
          )
        ''');

        await db.execute('''
          CREATE TABLE IF NOT EXISTS review_logs (
            log_id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL,
            word TEXT NOT NULL,
            topic_name TEXT DEFAULT 'Đồ vật',
            review_mode TEXT NOT NULL DEFAULT 'flashcard',
            is_correct INTEGER NOT NULL,
            confidence_level INTEGER NOT NULL,
            reaction_time_ms INTEGER NOT NULL,
            quality_score INTEGER NOT NULL,
            ease_after REAL NOT NULL,
            interval_after_days INTEGER NOT NULL,
            hour_of_day INTEGER NOT NULL,
            time_slot TEXT NOT NULL,
            reviewed_at TEXT NOT NULL,
            synced INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE IF NOT EXISTS ai_recognition_feedback (
            feedback_id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL,
            detection_engine TEXT NOT NULL,
            model_name TEXT DEFAULT '',
            detected_words_count INTEGER NOT NULL DEFAULT 0,
            detected_words_csv TEXT DEFAULT '',
            primary_topic TEXT DEFAULT 'Đồ vật',
            accuracy_rating INTEGER NOT NULL,
            context_rating INTEGER NOT NULL,
            error_category TEXT NOT NULL DEFAULT 'none',
            comment TEXT DEFAULT '',
            created_at TEXT NOT NULL,
            synced INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );
    return _db!;
  }

  /// Records a contextual vocabulary card created via Gemini/YOLO/manual flow.
  Future<void> recordVocabCard({
    required String word,
    required String meaningVi,
    String phonetic = '',
    String definitionEn = '',
    String exampleEn = '',
    String topicName = 'Đồ vật',
    String sourceEngine = 'gemini',
  }) async {
    try {
      final db = await _getDb();
      final userId = resolveCurrentUserId();
      final now = DateTime.now().toUtc().toIso8601String();
      final cardId = _uuid.v4();

      await db.insert(
        'vocab_cards',
        {
          'card_id': cardId,
          'user_id': userId,
          'word': word.trim().toLowerCase(),
          'phonetic': phonetic.trim(),
          'meaning_vi': meaningVi.trim(),
          'definition_en': definitionEn.trim(),
          'example_en': exampleEn.trim(),
          'topic_name': topicName.trim().isEmpty ? 'Đồ vật' : topicName.trim(),
          'source_engine': sourceEngine,
          'created_at': now,
          'synced': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      unawaited(syncPendingToSupabase());
    } catch (e) {
      debugPrint('recordVocabCard error: $e');
    }
  }

  /// Records a review interaction (reaction time + confidence level), computes
  /// the response-time-adjusted SM-2 schedule, updates `word_memory_states`,
  /// inserts a `review_logs` row, and triggers background Supabase sync.
  Future<AdaptiveSrsResult> recordReview({
    required String word,
    String meaningVi = '',
    String topicName = 'Đồ vật',
    required String reviewMode,
    required int confidenceLevel,
    required int reactionTimeMs,
    bool? explicitCorrect,
  }) async {
    final normalizedWord = word.trim().toLowerCase();
    final nowLocal = DateTime.now();
    final nowIso = nowLocal.toUtc().toIso8601String();
    final userId = resolveCurrentUserId();

    double prevEase = 2.5;
    int prevReps = 0;
    int prevInterval = 1;
    int prevCorrect = 0;
    int prevIncorrect = 0;
    int prevAvgReaction = 0;
    String effectiveMeaning = meaningVi.trim();
    String effectiveTopic =
        topicName.trim().isEmpty ? 'Đồ vật' : topicName.trim();

    Database? db;
    try {
      db = await _getDb();
      final existing = await db.query(
        'word_memory_states',
        where: 'user_id = ? AND word = ?',
        whereArgs: [userId, normalizedWord],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final row = existing.first;
        prevEase = (row['ease_factor'] as num?)?.toDouble() ?? 2.5;
        prevReps = (row['repetitions'] as num?)?.toInt() ?? 0;
        prevInterval = (row['interval_days'] as num?)?.toInt() ?? 1;
        prevCorrect = (row['correct_count'] as num?)?.toInt() ?? 0;
        prevIncorrect = (row['incorrect_count'] as num?)?.toInt() ?? 0;
        prevAvgReaction = (row['avg_reaction_ms'] as num?)?.toInt() ?? 0;
        if (effectiveMeaning.isEmpty) {
          effectiveMeaning = (row['meaning_vi'] as String?) ?? '';
        }
        if (effectiveTopic == 'Đồ vật' &&
            ((row['topic_name'] as String?)?.isNotEmpty ?? false)) {
          effectiveTopic = row['topic_name'] as String;
        }
      }
    } catch (e) {
      debugPrint('recordReview DB read warning: $e');
    }

    final srs = AdaptiveSrsEngine.calculateNext(
      easeFactor: prevEase,
      repetitions: prevReps,
      intervalDays: prevInterval,
      confidenceLevel: confidenceLevel,
      reactionTimeMs: reactionTimeMs,
      explicitCorrect: explicitCorrect,
      now: nowLocal,
    );

    final newCorrect = prevCorrect + (srs.isCorrect ? 1 : 0);
    final newIncorrect = prevIncorrect + (srs.isCorrect ? 0 : 1);
    final totalAttempts = newCorrect + newIncorrect;
    final clampedReaction = reactionTimeMs.clamp(0, 120000);
    final newAvgReaction = totalAttempts <= 1
        ? clampedReaction
        : (((prevAvgReaction * (totalAttempts - 1)) + clampedReaction) /
                totalAttempts)
            .round();

    final difficultyScore = AdaptiveSrsEngine.computePersonalDifficultyScore(
      correctCount: newCorrect,
      incorrectCount: newIncorrect,
      avgReactionMs: newAvgReaction,
      easeFactor: srs.newEaseFactor,
    );

    final timeSlot = AdaptiveSrsEngine.classifyTimeSlot(nowLocal);

    if (db != null) {
      try {
        final stateId = '${userId}_$normalizedWord';
        await db.insert(
          'word_memory_states',
          {
            'state_id': stateId,
            'user_id': userId,
            'word': normalizedWord,
            'meaning_vi': effectiveMeaning,
            'topic_name': effectiveTopic,
            'ease_factor': srs.newEaseFactor,
            'repetitions': srs.newRepetitions,
            'interval_days': srs.newIntervalDays,
            'correct_count': newCorrect,
            'incorrect_count': newIncorrect,
            'avg_reaction_ms': newAvgReaction,
            'difficulty_score': difficultyScore,
            'next_review_at': srs.nextReviewAt.toUtc().toIso8601String(),
            'last_reviewed_at': nowIso,
            'synced': 0,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        await db.insert(
          'review_logs',
          {
            'log_id': _uuid.v4(),
            'user_id': userId,
            'word': normalizedWord,
            'topic_name': effectiveTopic,
            'review_mode': reviewMode,
            'is_correct': srs.isCorrect ? 1 : 0,
            'confidence_level': confidenceLevel.clamp(1, 4),
            'reaction_time_ms': clampedReaction,
            'quality_score': srs.qualityScore,
            'ease_after': srs.newEaseFactor,
            'interval_after_days': srs.newIntervalDays,
            'hour_of_day': nowLocal.hour,
            'time_slot': timeSlot,
            'reviewed_at': nowIso,
            'synced': 0,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        unawaited(syncPendingToSupabase());
      } catch (e) {
        debugPrint('recordReview DB write warning: $e');
      }
    }

    return srs;
  }

  /// Records a 1–5 star AI recognition quality evaluation (Golden Dataset &
  /// error analysis for Chapter 3 of the thesis).
  Future<void> recordAiFeedback({
    required String detectionEngine,
    required String modelName,
    required List<String> detectedWords,
    required String primaryTopic,
    required int accuracyRating,
    required int contextRating,
    required String errorCategory,
    String comment = '',
  }) async {
    try {
      final db = await _getDb();
      final userId = resolveCurrentUserId();
      await db.insert(
        'ai_recognition_feedback',
        {
          'feedback_id': _uuid.v4(),
          'user_id': userId,
          'detection_engine': detectionEngine == 'gemini' ? 'gemini' : 'yolo',
          'model_name': modelName.trim(),
          'detected_words_count': detectedWords.length,
          'detected_words_csv': detectedWords.join(', '),
          'primary_topic':
              primaryTopic.trim().isEmpty ? 'Đồ vật' : primaryTopic.trim(),
          'accuracy_rating': accuracyRating.clamp(1, 5),
          'context_rating': contextRating.clamp(1, 5),
          'error_category': errorCategory,
          'comment': comment.trim(),
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'synced': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      unawaited(syncPendingToSupabase());
    } catch (e) {
      debugPrint('recordAiFeedback error: $e');
    }
  }

  /// Aggregates Personal Learning Analytics for the current learner.
  Future<PersonalAnalyticsSnapshot> getPersonalAnalytics() async {
    final db = await _getDb();
    final userId = resolveCurrentUserId();

    final logs = await db.query(
      'review_logs',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'reviewed_at ASC',
    );

    final states = await db.query(
      'word_memory_states',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'difficulty_score DESC',
    );

    final totalReviews = logs.length;
    int totalCorrect = 0;
    int totalReaction = 0;

    final byDay = <String, List<Map<String, Object?>>>{};
    final bySlot = <String, List<Map<String, Object?>>>{
      'morning': [],
      'noon': [],
      'afternoon': [],
      'evening': [],
    };

    for (final row in logs) {
      final isCorrect = ((row['is_correct'] as num?)?.toInt() ?? 0) == 1;
      final reaction = (row['reaction_time_ms'] as num?)?.toInt() ?? 0;
      if (isCorrect) totalCorrect++;
      totalReaction += reaction;

      final reviewedAtStr = (row['reviewed_at'] as String?) ?? '';
      final dt = DateTime.tryParse(reviewedAtStr)?.toLocal() ?? DateTime.now();
      final key =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      byDay.putIfAbsent(key, () => []).add(row);

      final slot = (row['time_slot'] as String?) ??
          AdaptiveSrsEngine.classifyTimeSlot(dt);
      bySlot.putIfAbsent(slot, () => []).add(row);
    }

    final sortedDayKeys = byDay.keys.toList()..sort();
    final recentDayKeys = sortedDayKeys.length > 7
        ? sortedDayKeys.sublist(sortedDayKeys.length - 7)
        : sortedDayKeys;

    final dailyRetention = <DailyRetentionPoint>[];
    for (final key in recentDayKeys) {
      final items = byDay[key]!;
      final correct = items
          .where((e) => ((e['is_correct'] as num?)?.toInt() ?? 0) == 1)
          .length;
      final reactionSum = items.fold<int>(
        0,
        (acc, e) => acc + ((e['reaction_time_ms'] as num?)?.toInt() ?? 0),
      );
      final parts = key.split('-');
      final shortLabel =
          parts.length == 3 ? '${parts[2]}/${parts[1]}' : key;
      dailyRetention.add(
        DailyRetentionPoint(
          dateKey: key,
          label: shortLabel,
          totalReviews: items.length,
          correctReviews: correct,
          retentionRate:
              items.isEmpty ? 0.0 : (correct * 100.0) / items.length,
          avgReactionMs:
              items.isEmpty ? 0 : (reactionSum / items.length).round(),
        ),
      );
    }

    final timeWindows = <TimeWindowStat>[];
    String bestSlot = 'Chưa đủ dữ liệu';
    double bestScore = -1;

    for (final slot in const ['morning', 'noon', 'afternoon', 'evening']) {
      final items = bySlot[slot] ?? const [];
      final correct = items
          .where((e) => ((e['is_correct'] as num?)?.toInt() ?? 0) == 1)
          .length;
      final rate = items.isEmpty ? 0.0 : (correct * 100.0) / items.length;
      final reactionSum = items.fold<int>(
        0,
        (acc, e) => acc + ((e['reaction_time_ms'] as num?)?.toInt() ?? 0),
      );
      final avgMs = items.isEmpty ? 0 : (reactionSum / items.length).round();

      timeWindows.add(
        TimeWindowStat(
          slot: slot,
          label: AdaptiveSrsEngine.timeSlotLabel(slot),
          totalReviews: items.length,
          retentionRate: rate,
          avgReactionMs: avgMs,
        ),
      );

      if (items.isNotEmpty) {
        // Weight retention rate primarily, with tie-breaker for faster response
        final windowScore = rate - (avgMs / 2000.0);
        if (windowScore > bestScore) {
          bestScore = windowScore;
          bestSlot = AdaptiveSrsEngine.timeSlotLabel(slot);
        }
      }
    }

    final now = DateTime.now();
    int dueCount = 0;
    final difficultWords = <WordDifficultyItem>[];

    for (final row in states) {
      final nextReview =
          DateTime.tryParse((row['next_review_at'] as String?) ?? '')
                  ?.toLocal() ??
              now;
      if (!nextReview.isAfter(now)) dueCount++;

      difficultWords.add(
        WordDifficultyItem(
          word: (row['word'] as String?) ?? '',
          meaningVi: (row['meaning_vi'] as String?) ?? '',
          topicName: (row['topic_name'] as String?) ?? 'Đồ vật',
          easeFactor: (row['ease_factor'] as num?)?.toDouble() ?? 2.5,
          intervalDays: (row['interval_days'] as num?)?.toInt() ?? 1,
          correctCount: (row['correct_count'] as num?)?.toInt() ?? 0,
          incorrectCount: (row['incorrect_count'] as num?)?.toInt() ?? 0,
          avgReactionMs: (row['avg_reaction_ms'] as num?)?.toInt() ?? 0,
          difficultyScore:
              (row['difficulty_score'] as num?)?.toDouble() ?? 0.0,
          nextReviewAt: nextReview,
        ),
      );
    }

    final pendingCount = await _countPendingSyncRows(db);

    return PersonalAnalyticsSnapshot(
      totalReviews: totalReviews,
      overallRetentionRate:
          totalReviews == 0 ? 0.0 : (totalCorrect * 100.0) / totalReviews,
      avgReactionMs:
          totalReviews == 0 ? 0 : (totalReaction / totalReviews).round(),
      dueWordsCount: dueCount,
      trackedWordsCount: states.length,
      peakTimeSlotLabel: bestSlot,
      dailyRetention: dailyRetention,
      timeWindows: timeWindows,
      difficultWords: difficultWords,
      pendingSyncCount: pendingCount,
    );
  }

  /// Tests Supabase PostgreSQL REST API connectivity using configured or
  /// override credentials.
  Future<SupabaseTestResult> testSupabaseConnection({
    String? overrideUrl,
    String? overrideAnonKey,
  }) async {
    final rawUrl = (overrideUrl ?? supabaseUrl).trim();
    final url =
        rawUrl.endsWith('/') ? rawUrl.substring(0, rawUrl.length - 1) : rawUrl;
    final key = (overrideAnonKey ?? supabaseAnonKey).trim();

    if (!url.startsWith('http') || key.isEmpty) {
      return const SupabaseTestResult(
        ok: false,
        message: 'Vui lòng nhập đầy đủ Project URL và Anon Public Key.',
      );
    }

    try {
      final res = await http
          .get(
            Uri.parse('$url/rest/v1/topics?select=topic_id,name&limit=3'),
            headers: buildSupabaseHeaders(key),
          )
          .timeout(const Duration(seconds: 12));

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return const SupabaseTestResult(
          ok: true,
          message:
              'Kết nối Supabase PostgreSQL thành công! Đã nhận diện đầy đủ bảng quan hệ.',
        );
      }

      if (res.statusCode == 404 || res.body.contains('does not exist')) {
        return const SupabaseTestResult(
          ok: false,
          message:
              'Đã kết nối dự án Supabase nhưng chưa tạo bảng. Hãy chạy file docs/supabase_schema.sql trong SQL Editor!',
        );
      }

      return SupabaseTestResult(
        ok: false,
        message: 'Lỗi Supabase (${res.statusCode}): ${res.body}',
      );
    } catch (e) {
      return SupabaseTestResult(
        ok: false,
        message: 'Không thể kết nối tới Supabase: $e',
      );
    }
  }

  /// Pushes all unsynced local SQLite records (`synced = 0`) to Supabase
  /// PostgreSQL tables (`app_users`, `vocab_cards`, `word_memory_states`,
  /// `review_logs`, `ai_recognition_feedback`). Returns total synced rows.
  Future<int> syncPendingToSupabase() async {
    if (!isSupabaseConfigured) return 0;

    try {
      final db = await _getDb();
      final userId = resolveCurrentUserId();
      final headers = _supabaseWriteHeaders();

      // Ensure FK parent row exists in app_users
      await http
          .post(
            Uri.parse('$supabaseUrl/rest/v1/app_users?on_conflict=user_id'),
            headers: headers,
            body: jsonEncode([
              {
                'user_id': userId,
                'email': resolveCurrentUserEmail(),
                'display_name': resolveCurrentUserName(),
                'role': isAdminUnlocked ? 'admin' : 'student',
                'updated_at': DateTime.now().toUtc().toIso8601String(),
              },
            ]),
          )
          .timeout(const Duration(seconds: 10));

      int totalSynced = 0;

      totalSynced += await _syncTable(
        db: db,
        table: 'vocab_cards',
        pkColumn: 'card_id',
        conflictTarget: 'card_id',
        headers: headers,
      );

      totalSynced += await _syncTable(
        db: db,
        table: 'word_memory_states',
        pkColumn: 'state_id',
        conflictTarget: 'state_id',
        headers: headers,
      );

      totalSynced += await _syncTable(
        db: db,
        table: 'review_logs',
        pkColumn: 'log_id',
        conflictTarget: 'log_id',
        headers: headers,
        boolColumns: const {'is_correct'},
      );

      totalSynced += await _syncTable(
        db: db,
        table: 'ai_recognition_feedback',
        pkColumn: 'feedback_id',
        conflictTarget: 'feedback_id',
        headers: headers,
      );

      return totalSynced;
    } catch (e) {
      debugPrint('Supabase sync skipped: $e');
      return 0;
    }
  }

  Future<int> _syncTable({
    required Database db,
    required String table,
    required String pkColumn,
    required String conflictTarget,
    required Map<String, String> headers,
    Set<String> boolColumns = const {},
  }) async {
    final rows = await db.query(table, where: 'synced = 0', limit: 100);
    if (rows.isEmpty) return 0;

    final payload = rows.map((row) {
      final map = Map<String, dynamic>.from(row)..remove('synced');
      for (final col in boolColumns) {
        if (map.containsKey(col)) {
          map[col] = ((map[col] as num?)?.toInt() ?? 0) == 1;
        }
      }
      return map;
    }).toList(growable: false);

    final res = await http
        .post(
          Uri.parse('$supabaseUrl/rest/v1/$table?on_conflict=$conflictTarget'),
          headers: headers,
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));

    if (res.statusCode >= 200 && res.statusCode < 300) {
      final batch = db.batch();
      for (final row in rows) {
        batch.update(
          table,
          {'synced': 1},
          where: '$pkColumn = ?',
          whereArgs: [row[pkColumn]],
        );
      }
      await batch.commit(noResult: true);
      return rows.length;
    }

    debugPrint('Supabase sync failed for $table (${res.statusCode}): ${res.body}');
    return 0;
  }

  /// Builds PostgREST headers compatible with both Supabase's modern
  /// Publishable API keys (`sb_publishable_...`, sent via `apikey` only)
  /// and legacy JWT `anon` keys (`eyJ...`, sent via both `apikey` and
  /// `Authorization: Bearer`).
  @visibleForTesting
  static Map<String, String> buildSupabaseHeaders(
    String apiKey, {
    bool isWrite = false,
  }) {
    final trimmed = apiKey.trim();
    final isLegacyJwt =
        !trimmed.startsWith('sb_') && trimmed.split('.').length == 3;
    return {
      'apikey': trimmed,
      if (isLegacyJwt) 'Authorization': 'Bearer $trimmed',
      if (isWrite) ...{
        'Content-Type': 'application/json',
        'Prefer': 'resolution=merge-duplicates,return=minimal',
      },
    };
  }

  Map<String, String> _supabaseReadHeaders() =>
      buildSupabaseHeaders(supabaseAnonKey);

  Map<String, String> _supabaseWriteHeaders() =>
      buildSupabaseHeaders(supabaseAnonKey, isWrite: true);

  Future<int> _countPendingSyncRows(Database db) async {
    int total = 0;
    for (final t in const [
      'vocab_cards',
      'word_memory_states',
      'review_logs',
      'ai_recognition_feedback',
    ]) {
      final res =
          await db.rawQuery('SELECT COUNT(*) AS cnt FROM $t WHERE synced = 0');
      total += (res.first['cnt'] as num?)?.toInt() ?? 0;
    }
    return total;
  }

  /// Loads system-wide Admin analytics. Uses Supabase PostgreSQL if configured
  /// and reachable; otherwise aggregates from local SQLite tables seamlessly.
  Future<AdminOverviewSnapshot> getAdminOverview() async {
    final db = await _getDb();
    final pendingCount = await _countPendingSyncRows(db);

    if (isSupabaseConfigured) {
      try {
        await syncPendingToSupabase();
        final cloud = await _fetchCloudAdminOverview(pendingCount);
        if (cloud != null) return cloud;
      } catch (e) {
        debugPrint('Cloud Admin overview fallback to local SQLite: $e');
      }
    }

    return _buildLocalAdminOverview(db, pendingCount);
  }

  Future<AdminOverviewSnapshot?> _fetchCloudAdminOverview(
    int pendingCount,
  ) async {
    final headers = _supabaseReadHeaders();
    final responses = await Future.wait([
      http
          .get(
            Uri.parse('$supabaseUrl/rest/v1/app_users?select=user_id'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 10)),
      http
          .get(
            Uri.parse('$supabaseUrl/rest/v1/vocab_cards?select=card_id'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 10)),
      http
          .get(
            Uri.parse(
              '$supabaseUrl/rest/v1/review_logs?select=is_correct,reaction_time_ms',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 10)),
      http
          .get(
            Uri.parse(
              '$supabaseUrl/rest/v1/ai_recognition_feedback?select=*&order=created_at.desc&limit=200',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 10)),
    ]);

    if (responses.any((r) => r.statusCode < 200 || r.statusCode >= 300)) {
      return null;
    }

    final users = jsonDecode(utf8.decode(responses[0].bodyBytes)) as List;
    final cards = jsonDecode(utf8.decode(responses[1].bodyBytes)) as List;
    final logs = jsonDecode(utf8.decode(responses[2].bodyBytes)) as List;
    final feedbacks = jsonDecode(utf8.decode(responses[3].bodyBytes)) as List;

    return _assembleAdminSnapshot(
      isCloudSource: true,
      totalUsers: users.length,
      totalVocabCards: cards.length,
      rawLogs: logs.cast<Map<String, dynamic>>(),
      rawFeedbacks: feedbacks.cast<Map<String, dynamic>>(),
      pendingLocalSyncCount: pendingCount,
    );
  }

  Future<AdminOverviewSnapshot> _buildLocalAdminOverview(
    Database db,
    int pendingCount,
  ) async {
    final cards = await db.query('vocab_cards');
    final logs = await db.query('review_logs');
    final feedbacks = await db.query(
      'ai_recognition_feedback',
      orderBy: 'created_at DESC',
      limit: 200,
    );

    final distinctUsers = <String>{
      for (final c in cards) (c['user_id'] as String?) ?? '',
      for (final l in logs) (l['user_id'] as String?) ?? '',
      for (final f in feedbacks) (f['user_id'] as String?) ?? '',
    }..removeWhere((e) => e.isEmpty);

    return _assembleAdminSnapshot(
      isCloudSource: false,
      totalUsers: math.max(1, distinctUsers.length),
      totalVocabCards: cards.length,
      rawLogs: logs,
      rawFeedbacks: feedbacks,
      pendingLocalSyncCount: pendingCount,
    );
  }

  AdminOverviewSnapshot _assembleAdminSnapshot({
    required bool isCloudSource,
    required int totalUsers,
    required int totalVocabCards,
    required List<Map<String, Object?>> rawLogs,
    required List<Map<String, Object?>> rawFeedbacks,
    required int pendingLocalSyncCount,
  }) {
    int correctCount = 0;
    int reactionSum = 0;

    for (final row in rawLogs) {
      final rawCorrect = row['is_correct'];
      final ok = rawCorrect == true || rawCorrect == 1;
      if (ok) correctCount++;
      reactionSum += (row['reaction_time_ms'] as num?)?.toInt() ?? 0;
    }

    final avgRetention =
        rawLogs.isEmpty ? 0.0 : (correctCount * 100.0) / rawLogs.length;
    final avgReaction =
        rawLogs.isEmpty ? 0 : (reactionSum / rawLogs.length).round();

    int accSum = 0;
    int ctxSum = 0;
    final errorBreakdown = <String, int>{};
    final grouped = <String, List<AiFeedbackRecord>>{};
    final parsedFeedbacks = <AiFeedbackRecord>[];

    for (final row in rawFeedbacks) {
      final rec = AiFeedbackRecord(
        feedbackId: (row['feedback_id'] ?? '').toString(),
        userId: (row['user_id'] ?? '').toString(),
        detectionEngine: (row['detection_engine'] ?? 'yolo').toString(),
        modelName: (row['model_name'] ?? '').toString(),
        detectedWordsCount:
            (row['detected_words_count'] as num?)?.toInt() ?? 0,
        detectedWordsCsv: (row['detected_words_csv'] ?? '').toString(),
        primaryTopic: (row['primary_topic'] ?? 'Đồ vật').toString(),
        accuracyRating: (row['accuracy_rating'] as num?)?.toInt() ?? 0,
        contextRating: (row['context_rating'] as num?)?.toInt() ?? 0,
        errorCategory: (row['error_category'] ?? 'none').toString(),
        comment: (row['comment'] ?? '').toString(),
        createdAt: DateTime.tryParse((row['created_at'] ?? '').toString())
                ?.toLocal() ??
            DateTime.now(),
      );
      parsedFeedbacks.add(rec);
      accSum += rec.accuracyRating;
      ctxSum += rec.contextRating;
      errorBreakdown[rec.errorCategory] =
          (errorBreakdown[rec.errorCategory] ?? 0) + 1;
      grouped
          .putIfAbsent('${rec.primaryTopic}__${rec.detectionEngine}', () => [])
          .add(rec);
    }

    final topicStats = grouped.values.map((list) {
      final first = list.first;
      final avgAcc =
          list.fold<int>(0, (s, e) => s + e.accuracyRating) / list.length;
      final avgCtx =
          list.fold<int>(0, (s, e) => s + e.contextRating) / list.length;
      final errors = list.where((e) => e.errorCategory != 'none').length;
      return TopicAiQualityStat(
        topic: first.primaryTopic,
        engine: first.detectionEngine,
        sampleCount: list.length,
        avgAccuracyRating: avgAcc,
        avgContextRating: avgCtx,
        errorCount: errors,
      );
    }).toList()
      ..sort((a, b) => b.sampleCount.compareTo(a.sampleCount));

    return AdminOverviewSnapshot(
      isCloudSource: isCloudSource,
      totalUsers: totalUsers,
      totalVocabCards: totalVocabCards,
      totalReviewLogs: rawLogs.length,
      avgRetentionRate: avgRetention,
      avgReactionMs: avgReaction,
      totalAiFeedbacks: parsedFeedbacks.length,
      avgAiAccuracyRating:
          parsedFeedbacks.isEmpty ? 0.0 : accSum / parsedFeedbacks.length,
      avgAiContextRating:
          parsedFeedbacks.isEmpty ? 0.0 : ctxSum / parsedFeedbacks.length,
      topicAiStats: topicStats,
      errorBreakdown: errorBreakdown,
      recentFeedbacks: parsedFeedbacks.take(20).toList(growable: false),
      pendingLocalSyncCount: pendingLocalSyncCount,
    );
  }

  /// Exports a table (`review_logs`, `word_memory_states`, or
  /// `ai_recognition_feedback`) to a UTF-8 BOM CSV file (Excel-friendly for
  /// Vietnamese text) and opens the native Share Sheet.
  Future<String> exportTableCsv({
    required String tableName,
    bool preferCloud = true,
  }) async {
    List<Map<String, Object?>> rows = [];

    if (preferCloud && isSupabaseConfigured) {
      try {
        final res = await http
            .get(
              Uri.parse('$supabaseUrl/rest/v1/$tableName?select=*&limit=2000'),
              headers: _supabaseReadHeaders(),
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final list = jsonDecode(utf8.decode(res.bodyBytes)) as List;
          rows = list.cast<Map<String, Object?>>();
        }
      } catch (e) {
        debugPrint('Cloud CSV export fallback to local SQLite: $e');
      }
    }

    if (rows.isEmpty) {
      final db = await _getDb();
      rows = await db.query(tableName);
    }

    final csvContent = buildCsvString(rows);
    final tempDir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final filePath = '${tempDir.path}/snaplingua_${tableName}_$ts.csv';

    // Write UTF-8 with BOM (\uFEFF) so Microsoft Excel opens Vietnamese cleanly
    await File(filePath).writeAsString('\uFEFF$csvContent', encoding: utf8);

    await Share.shareXFiles(
      [XFile(filePath, mimeType: 'text/csv')],
      text: 'Dữ liệu thực nghiệm SnapLingua ($tableName — ${rows.length} dòng)',
    );

    return filePath;
  }

  @visibleForTesting
  static String buildCsvString(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return 'empty\n';
    final columns = rows.first.keys.where((k) => k != 'synced').toList();
    final buffer = StringBuffer();
    buffer.writeln(columns.map(_csvEscape).join(','));
    for (final row in rows) {
      buffer.writeln(
        columns.map((c) => _csvEscape('${row[c] ?? ''}')).join(','),
      );
    }
    return buffer.toString();
  }

  static String _csvEscape(String value) {
    final needsQuote =
        value.contains(',') || value.contains('"') || value.contains('\n');
    if (!needsQuote) return value;
    return '"${value.replaceAll('"', '""')}"';
  }
}
