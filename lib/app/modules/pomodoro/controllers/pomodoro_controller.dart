import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../../../data/models/realm/community_model.dart';
import '../../../data/services/auth_service.dart';
import '../../../data/services/daily_progress_service.dart';
import '../../../data/services/realm_service.dart';
import '../../../routes/app_pages.dart';
import '../../home/controllers/home_controller.dart';

enum PomodoroMode {
  focus,
  shortBreak,
  longBreak,
}

/// Manages the Pomodoro focus timer, 4-session cycle progression, sound alerts,
/// local daily/lifetime focus statistics, and XP rewards.
class PomodoroController extends GetxController {
  PomodoroController({this.enablePersistence = true});

  static PomodoroController get to => Get.find<PomodoroController>();

  final bool enablePersistence;

  static const int sessionsPerLongBreak = 4;

  static const String _kFocusMinutes = 'pomodoro_focus_minutes';
  static const String _kShortBreakMinutes = 'pomodoro_short_break_minutes';
  static const String _kLongBreakMinutes = 'pomodoro_long_break_minutes';
  static const String _kSoundEnabled = 'pomodoro_sound_enabled';
  static const String _kTodayDate = 'pomodoro_today_date';
  static const String _kTodaySessions = 'pomodoro_today_sessions';
  static const String _kTodayMinutes = 'pomodoro_today_minutes';
  static const String _kTotalSessions = 'pomodoro_total_sessions';
  static const String _kTotalMinutes = 'pomodoro_total_minutes';

  final Rx<PomodoroMode> mode = PomodoroMode.focus.obs;
  final RxBool isRunning = false.obs;
  final RxBool soundEnabled = true.obs;

  final RxInt focusMinutes = 25.obs;
  final RxInt shortBreakMinutes = 5.obs;
  final RxInt longBreakMinutes = 15.obs;

  final RxInt remainingSeconds = (25 * 60).obs;
  final RxInt cycleFocusCount = 0.obs;

  final RxInt todaySessions = 0.obs;
  final RxInt todayFocusMinutes = 0.obs;
  final RxInt totalSessions = 0.obs;
  final RxInt totalFocusMinutes = 0.obs;

  Timer? _ticker;
  AudioPlayer? _audioPlayer;

  @override
  void onInit() {
    super.onInit();
    _loadPersistedState();
  }

  @override
  void onClose() {
    _ticker?.cancel();
    _audioPlayer?.dispose();
    super.onClose();
  }

  GetStorage? _safeBox() {
    if (!enablePersistence) return null;
    try {
      return GetStorage();
    } catch (_) {
      return null;
    }
  }

  String _todayKey([DateTime? now]) {
    final d = now ?? DateTime.now();
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }

  void _loadPersistedState() {
    final box = _safeBox();
    if (box == null) {
      remainingSeconds.value = currentModeDurationSeconds;
      return;
    }

    focusMinutes.value = (box.read<int>(_kFocusMinutes) ?? 25).clamp(1, 90);
    shortBreakMinutes.value =
        (box.read<int>(_kShortBreakMinutes) ?? 5).clamp(1, 30);
    longBreakMinutes.value =
        (box.read<int>(_kLongBreakMinutes) ?? 15).clamp(5, 60);
    soundEnabled.value = box.read<bool>(_kSoundEnabled) ?? true;

    totalSessions.value = box.read<int>(_kTotalSessions) ?? 0;
    totalFocusMinutes.value = box.read<int>(_kTotalMinutes) ?? 0;

    final savedDate = box.read<String>(_kTodayDate);
    if (savedDate == _todayKey()) {
      todaySessions.value = box.read<int>(_kTodaySessions) ?? 0;
      todayFocusMinutes.value = box.read<int>(_kTodayMinutes) ?? 0;
    } else {
      todaySessions.value = 0;
      todayFocusMinutes.value = 0;
      box.write(_kTodayDate, _todayKey());
      box.write(_kTodaySessions, 0);
      box.write(_kTodayMinutes, 0);
    }

    remainingSeconds.value = currentModeDurationSeconds;
  }

  void _saveStats() {
    final box = _safeBox();
    if (box == null) return;
    box.write(_kTodayDate, _todayKey());
    box.write(_kTodaySessions, todaySessions.value);
    box.write(_kTodayMinutes, todayFocusMinutes.value);
    box.write(_kTotalSessions, totalSessions.value);
    box.write(_kTotalMinutes, totalFocusMinutes.value);
  }

  void _savePreferences() {
    final box = _safeBox();
    if (box == null) return;
    box.write(_kFocusMinutes, focusMinutes.value);
    box.write(_kShortBreakMinutes, shortBreakMinutes.value);
    box.write(_kLongBreakMinutes, longBreakMinutes.value);
    box.write(_kSoundEnabled, soundEnabled.value);
  }

  int get currentModeDurationSeconds {
    switch (mode.value) {
      case PomodoroMode.focus:
        return focusMinutes.value * 60;
      case PomodoroMode.shortBreak:
        return shortBreakMinutes.value * 60;
      case PomodoroMode.longBreak:
        return longBreakMinutes.value * 60;
    }
  }

  double get progress {
    final total = currentModeDurationSeconds;
    if (total <= 0) return 0.0;
    final elapsed = total - remainingSeconds.value;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  String get formattedTime {
    final total = remainingSeconds.value.clamp(0, 999 * 60);
    final minutes = (total ~/ 60).toString().padLeft(2, '0');
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String get modeTitle {
    switch (mode.value) {
      case PomodoroMode.focus:
        return 'Tập trung học';
      case PomodoroMode.shortBreak:
        return 'Nghỉ ngắn';
      case PomodoroMode.longBreak:
        return 'Nghỉ dài';
    }
  }

  String get modeSubtitle {
    switch (mode.value) {
      case PomodoroMode.focus:
        return 'Tập trung ôn từ vựng, tránh xao nhãng';
      case PomodoroMode.shortBreak:
        return 'Uống nước, thư giãn mắt vài phút nhé';
      case PomodoroMode.longBreak:
        return 'Bạn đã hoàn thành 1 chu kỳ — nghỉ dài nạp năng lượng!';
    }
  }

  String get mascotAsset {
    switch (mode.value) {
      case PomodoroMode.focus:
        return 'assets/images/chimcanhcut/chim_nhachoc.png';
      case PomodoroMode.shortBreak:
        return 'assets/images/chimcanhcut/chim_uongnuoc.png';
      case PomodoroMode.longBreak:
        return 'assets/images/chimcanhcut/chim_ngu.png';
    }
  }

  void toggleTimer() {
    if (isRunning.value) {
      pauseTimer();
    } else {
      startTimer();
    }
  }

  void startTimer() {
    if (isRunning.value) return;
    if (remainingSeconds.value <= 0) {
      remainingSeconds.value = currentModeDurationSeconds;
    }
    _playSound('sounds/click.wav');
    isRunning.value = true;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (remainingSeconds.value > 1) {
        remainingSeconds.value -= 1;
      } else {
        remainingSeconds.value = 0;
        completeCurrentPhase();
      }
    });
  }

  void pauseTimer() {
    _ticker?.cancel();
    _ticker = null;
    isRunning.value = false;
  }

  void resetTimer() {
    pauseTimer();
    remainingSeconds.value = currentModeDurationSeconds;
  }

  void switchMode(PomodoroMode nextMode) {
    pauseTimer();
    mode.value = nextMode;
    remainingSeconds.value = currentModeDurationSeconds;
  }

  void setFocusPreset(int minutes) {
    final clamped = minutes.clamp(1, 90);
    focusMinutes.value = clamped;
    _savePreferences();
    if (mode.value == PomodoroMode.focus) {
      resetTimer();
    }
  }

  void updateDurations({
    required int focus,
    required int shortBreak,
    required int longBreak,
  }) {
    focusMinutes.value = focus.clamp(1, 90);
    shortBreakMinutes.value = shortBreak.clamp(1, 30);
    longBreakMinutes.value = longBreak.clamp(5, 60);
    _savePreferences();
    resetTimer();
  }

  void toggleSound() {
    soundEnabled.value = !soundEnabled.value;
    _savePreferences();
  }

  void skipPhase() {
    pauseTimer();
    if (mode.value == PomodoroMode.focus) {
      final nextIsLong =
          (cycleFocusCount.value + 1) >= sessionsPerLongBreak;
      mode.value =
          nextIsLong ? PomodoroMode.longBreak : PomodoroMode.shortBreak;
    } else {
      mode.value = PomodoroMode.focus;
    }
    remainingSeconds.value = currentModeDurationSeconds;
  }

  /// Completes the active phase, records focus statistics/XP, and advances to
  /// the next Pomodoro phase automatically.
  Future<void> completeCurrentPhase({bool showFeedback = true}) async {
    pauseTimer();
    _playSound('sounds/complete.wav');

    if (mode.value == PomodoroMode.focus) {
      final completedMinutes = focusMinutes.value;
      final xpReward = completedMinutes >= 15 ? 10 : 5;

      // Ensure day rollover if app stayed open past midnight
      final box = _safeBox();
      if (box != null && box.read<String>(_kTodayDate) != _todayKey()) {
        todaySessions.value = 0;
        todayFocusMinutes.value = 0;
      }

      todaySessions.value += 1;
      todayFocusMinutes.value += completedMinutes;
      totalSessions.value += 1;
      totalFocusMinutes.value += completedMinutes;
      _saveStats();

      cycleFocusCount.value += 1;
      final reachedLongBreak = cycleFocusCount.value >= sessionsPerLongBreak;
      if (reachedLongBreak) {
        cycleFocusCount.value = 0;
      }

      final nextMode =
          reachedLongBreak ? PomodoroMode.longBreak : PomodoroMode.shortBreak;
      mode.value = nextMode;
      remainingSeconds.value = currentModeDurationSeconds;

      await _recordSessionAndXp(
        minutes: completedMinutes,
        xpReward: xpReward,
      );

      if (showFeedback) {
        _showFocusCompletedDialog(
          completedMinutes: completedMinutes,
          xpReward: xpReward,
          nextMode: nextMode,
        );
      }
    } else {
      mode.value = PomodoroMode.focus;
      remainingSeconds.value = currentModeDurationSeconds;

      if (showFeedback && Get.context != null) {
        Get.snackbar(
          'Hết giờ nghỉ!',
          'Sẵn sàng bước vào phiên tập trung tiếp theo cùng SnapLingua nhé.',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: const Color(0xFF1CB0F6),
          colorText: Colors.white,
          duration: const Duration(seconds: 3),
        );
      }
    }
  }

  Future<void> _recordSessionAndXp({
    required int minutes,
    required int xpReward,
  }) async {
    final userId = _resolveUserId();

    // 1. Save offline study session in local Realm (safe, never blocks)
    try {
      if (Get.isRegistered<RealmService>()) {
        final realm = RealmService.to.realm;
        if (realm != null) {
          final now = DateTime.now();
          realm.write(() {
            realm.add(
              UserSession(
                'pomodoro_${now.millisecondsSinceEpoch}',
                userId,
                now.subtract(Duration(minutes: minutes)),
                xpReward,
                0,
                0,
                minutes,
                endTime: now,
                activityType: 'pomodoro',
              ),
            );
          });
        }
      }
    } catch (e) {
      debugPrint('Pomodoro Realm log skipped: $e');
    }

    // 2. Award XP via DailyProgressService if available & logged in
    try {
      if (userId != 'guest' && Get.isRegistered<DailyProgressService>()) {
        await DailyProgressService.to.awardXp(
          userId: userId,
          amount: xpReward,
          activity: DailyActivityType.other,
          sourceType: 'pomodoro',
          action: 'pomodoro_focus_complete',
          metadata: {'focus_minutes': minutes},
        );
      }
    } catch (e) {
      debugPrint('Pomodoro cloud XP skipped (offline/403): $e');
    }
  }

  String _resolveUserId() {
    if (Get.isRegistered<AuthService>()) {
      final auth = AuthService.to;
      if (auth.isLoggedIn && auth.currentUserId.isNotEmpty) {
        return auth.currentUserId;
      }
    }
    return 'guest';
  }

  void _showFocusCompletedDialog({
    required int completedMinutes,
    required int xpReward,
    required PomodoroMode nextMode,
  }) {
    if (Get.context == null) return;
    final nextLabel = nextMode == PomodoroMode.longBreak
        ? 'Nghỉ dài (${longBreakMinutes.value}p)'
        : 'Nghỉ ngắn (${shortBreakMinutes.value}p)';

    Get.dialog(
      Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/images/chimcanhcut/chim_chienthang.png',
                height: 92,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.emoji_events_rounded,
                  size: 64,
                  color: Color(0xFFF59E0B),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Hoàn thành phiên tập trung!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0B1D28),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Bạn vừa tập trung $completedMinutes phút và nhận +$xpReward XP.\nHôm nay bạn đã học ${todaySessions.value} phiên (${todayFocusMinutes.value} phút).',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF475569),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Get.back();
                        switchMode(PomodoroMode.focus);
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: const BorderSide(color: Color(0xFF1CB0F6)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Học tiếp',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1CB0F6),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Get.back();
                        startTimer();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1CB0F6),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        nextLabel,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _playSound(String assetRelativePath) async {
    if (!soundEnabled.value) return;
    try {
      _audioPlayer ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);
      await _audioPlayer!.stop();
      await _audioPlayer!.play(AssetSource(assetRelativePath));
    } catch (e) {
      debugPrint('Pomodoro sound skipped: $e');
    }
  }

  /// Navigates to the Review/Flashcard tab while keeping the Pomodoro timer
  /// ticking seamlessly in the background.
  void openVocabularyReview() {
    if (Get.isRegistered<HomeController>()) {
      Get.back();
      HomeController.to.changeTab(1);
    } else {
      Get.toNamed(Routes.review);
    }
  }
}
