import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../data/services/learning_analytics_service.dart';
import '../../../routes/app_pages.dart';
import '../../learning_session/controllers/learning_session_controller.dart';
import '../widgets/supabase_settings_sheet.dart';

class AnalyticsDashboardController extends GetxController {
  final _analytics = LearningAnalyticsService.instance;

  final RxBool isLoading = true.obs;
  final RxBool isSyncing = false.obs;
  final Rxn<PersonalAnalyticsSnapshot> snapshot =
      Rxn<PersonalAnalyticsSnapshot>();

  bool get isSupabaseConfigured => _analytics.isSupabaseConfigured;

  @override
  void onInit() {
    super.onInit();
    loadAnalytics();
  }

  Future<void> loadAnalytics() async {
    isLoading.value = true;
    try {
      snapshot.value = await _analytics.getPersonalAnalytics();
    } catch (e) {
      debugPrint('loadAnalytics error: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> syncNow() async {
    if (!_analytics.isSupabaseConfigured) {
      final saved = await SupabaseSettingsSheet.show();
      if (saved == true) {
        await loadAnalytics();
      }
      return;
    }

    isSyncing.value = true;
    try {
      final count = await _analytics.syncPendingToSupabase();
      await loadAnalytics();
      Get.snackbar(
        'Đồng bộ Supabase',
        count > 0
            ? 'Đã đồng bộ $count bản ghi lên PostgreSQL.'
            : 'Dữ liệu của bạn đã được đồng bộ đầy đủ.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: const Color(0xFF059669),
        colorText: Colors.white,
      );
    } finally {
      isSyncing.value = false;
    }
  }

  /// Starts an adaptive review session focused specifically on the student's
  /// hardest / due vocabulary words.
  Future<void> reviewDifficultWords() async {
    final data = snapshot.value;
    if (data == null || data.difficultWords.isEmpty) {
      Get.snackbar(
        'Chưa có dữ liệu',
        'Hãy ôn một vài thẻ Flashcard hoặc Quiz để hệ thống phân tích từ khó nhớ nhé!',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    final targets = data.difficultWords.take(10).map((item) {
      return LearningWord(
        vocabularyId: 'diff_${item.word}',
        word: item.word,
        translation: item.meaningVi.isNotEmpty ? item.meaningVi : item.word,
        srsEase: (item.easeFactor * 100).round(),
        srsIntervalDays: item.intervalDays,
        srsDueAt: item.nextReviewAt,
      );
    }).toList(growable: false);

    await Get.toNamed(
      Routes.learningSession,
      arguments: LearningSessionArguments(
        words: targets,
        round: LearningSessionController.roundFlashcard,
        sessionType: 'adaptive_review',
      ),
    );
    await loadAnalytics();
  }
}
