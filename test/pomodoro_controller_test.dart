import 'package:flutter_test/flutter_test.dart';
import 'package:snaplingua/app/modules/pomodoro/controllers/pomodoro_controller.dart';

void main() {
  group('PomodoroController', () {
    late PomodoroController controller;

    setUp(() {
      controller = PomodoroController(enablePersistence: false);
      controller.soundEnabled.value = false;
      controller.focusMinutes.value = 25;
      controller.shortBreakMinutes.value = 5;
      controller.longBreakMinutes.value = 15;
      controller.resetTimer();
    });

    tearDown(() {
      controller.onClose();
    });

    test('formats initial focus duration as 25:00', () {
      expect(controller.mode.value, PomodoroMode.focus);
      expect(controller.formattedTime, '25:00');
      expect(controller.progress, 0.0);
    });

    test('updates focus preset and switches modes cleanly', () {
      controller.setFocusPreset(15);
      expect(controller.focusMinutes.value, 15);
      expect(controller.formattedTime, '15:00');

      controller.switchMode(PomodoroMode.shortBreak);
      expect(controller.formattedTime, '05:00');

      controller.switchMode(PomodoroMode.longBreak);
      expect(controller.formattedTime, '15:00');
    });

    test('advances through 4 focus sessions to long break and tracks stats', () async {
      controller.setFocusPreset(25);

      for (var i = 1; i <= 3; i++) {
        await controller.completeCurrentPhase(showFeedback: false);
        expect(controller.todaySessions.value, i);
        expect(controller.todayFocusMinutes.value, i * 25);
        expect(controller.cycleFocusCount.value, i);
        expect(controller.mode.value, PomodoroMode.shortBreak);

        // Finish short break -> back to focus
        await controller.completeCurrentPhase(showFeedback: false);
        expect(controller.mode.value, PomodoroMode.focus);
      }

      // 4th focus session triggers long break and resets cycle counter
      await controller.completeCurrentPhase(showFeedback: false);
      expect(controller.todaySessions.value, 4);
      expect(controller.todayFocusMinutes.value, 100);
      expect(controller.cycleFocusCount.value, 0);
      expect(controller.mode.value, PomodoroMode.longBreak);
      expect(controller.formattedTime, '15:00');
    });
  });
}
