import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../../vocabulary_topic/controllers/vocabulary_topic_controller.dart';
import '../../../data/services/auth_service.dart';
import '../../../data/services/daily_progress_service.dart';
import '../../../data/services/learning_analytics_service.dart';

class VocabularyFlashcardController extends GetxController {
  late final List<VocabularyTopicItem> items;
  late final String topicName;
  late final PageController pageController;
  late final FlutterTts _tts;

  final RxInt _currentIndex = 0.obs;
  final RxBool _showBack = false.obs;
  final RxString lastScheduleFeedback = ''.obs;
  final RxMap<int, int> ratedConfidenceByIndex = <int, int>{}.obs;
  DateTime _cardShownAt = DateTime.now();

  int get currentIndex => _currentIndex.value;
  bool get isBackVisible => _showBack.value;
  bool get canGoBack => _currentIndex.value > 0;
  bool get canGoNext => _currentIndex.value < total - 1;
  int get total => items.length;
  int? get currentConfidence => ratedConfidenceByIndex[_currentIndex.value];

  @override
  void onInit() {
    super.onInit();
    _tts = FlutterTts();
    _initTts();
    final args = Get.arguments as Map<String, dynamic>?;
    final incomingItems =
        args != null && args['items'] is List<VocabularyTopicItem>
            ? args['items'] as List<VocabularyTopicItem>
            : null;
    if (incomingItems == null || incomingItems.isEmpty) {
      items = [];
      topicName = 'Flashcard';
      pageController = PageController();
      Future.microtask(Get.back);
      return;
    }
    items = incomingItems;
    topicName = args?['topicName'] as String? ?? 'Flashcard';
    pageController = PageController();
    _cardShownAt = DateTime.now();
  }

  @override
  void onClose() {
    _tts.stop();
    pageController.dispose();
    super.onClose();
  }

  void onPageChanged(int index) {
    _currentIndex.value = index;
    _showBack.value = false;
    _cardShownAt = DateTime.now();
  }

  /// Records learner confidence (1=Quên, 2=Khó, 3=Nhớ, 4=Rất dễ) together with
  /// reaction time (ms) and computes the adaptive SM-2 next review schedule.
  Future<void> rateCurrentCard(int confidenceLevel) async {
    if (items.isEmpty) return;
    final idx = _currentIndex.value.clamp(0, items.length - 1);
    final item = items[idx];
    final reactionMs =
        DateTime.now().difference(_cardShownAt).inMilliseconds.clamp(200, 60000);

    ratedConfidenceByIndex[idx] = confidenceLevel;

    final srs = await LearningAnalyticsService.instance.recordReview(
      word: item.word,
      meaningVi: item.translation,
      topicName: topicName,
      reviewMode: 'flashcard',
      confidenceLevel: confidenceLevel,
      reactionTimeMs: reactionMs,
    );

    final sec = (reactionMs / 1000.0).toStringAsFixed(1);
    lastScheduleFeedback.value =
        'Lịch ôn tiếp: +${srs.newIntervalDays} ngày • ${sec}s • EF ${srs.newEaseFactor}';

    if (canGoNext) {
      unawaited(
        Future.delayed(const Duration(milliseconds: 350), () {
          if (!isClosed && _currentIndex.value == idx && canGoNext) {
            nextCard();
          }
        }),
      );
    }
  }

  void toggleSide() {
    _showBack.toggle();
  }

  void toggleSideFor(int index) {
    if (_currentIndex.value != index) {
      pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
      return;
    }
    toggleSide();
  }

  void completeSession() async {
    final auth = Get.isRegistered<AuthService>() ? AuthService.to : null;
    final userId = (auth != null && auth.isLoggedIn && auth.currentUserId.isNotEmpty)
        ? auth.currentUserId
        : 'guest';
    final progressService =
        Get.isRegistered<DailyProgressService>() ? DailyProgressService.to : null;
    final xpAmount = items.isNotEmpty ? items.length : 0;

    if (progressService != null) {
      if (xpAmount > 0) {
        await progressService.awardXp(
          userId: userId,
          amount: xpAmount,
          activity: DailyActivityType.flashcard,
          sourceType: 'flashcard',
          action: 'flashcard_session',
          wordsCount: items.length,
          metadata: {'topic': topicName},
        );
      } else {
        await progressService.markActivity(
          userId: userId,
          activity: DailyActivityType.flashcard,
        );
      }
    }

    Get.back();
    Get.snackbar('Flashcard', 'Bạn đã hoàn thành ôn tập "$topicName"');
  }

  Future<void> playAudio(VocabularyTopicItem item) async {
    final text = item.word.trim();
    if (text.isEmpty) return;

    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {
      Get.snackbar(
        'Lỗi',
        'Không thể phát âm. Vui lòng thử lại.',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 1),
      );
    }
  }

  void previousCard() {
    if (!canGoBack) return;
    _showBack.value = false;
    pageController.previousPage(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  void nextCard() {
    if (!canGoNext) return;
    _showBack.value = false;
    pageController.nextPage(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Future<void> _initTts() async {
    try {
      final languages = await _tts.getLanguages;
      if (languages != null && languages.contains('en-US')) {
        await _tts.setLanguage('en-US');
      }
      await _tts.setPitch(1.0);
      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
    } catch (_) {
      // Ignore TTS init errors to avoid blocking UI
    }
  }
}
