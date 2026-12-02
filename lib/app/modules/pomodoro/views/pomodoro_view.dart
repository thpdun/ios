import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../controllers/pomodoro_controller.dart';

class PomodoroView extends GetView<PomodoroController> {
  const PomodoroView({super.key});

  Color _accentFor(PomodoroMode mode) {
    switch (mode) {
      case PomodoroMode.focus:
        return const Color(0xFF1CB0F6);
      case PomodoroMode.shortBreak:
        return const Color(0xFF02C39A);
      case PomodoroMode.longBreak:
        return const Color(0xFF6366F1);
    }
  }

  List<Color> _gradientFor(PomodoroMode mode) {
    switch (mode) {
      case PomodoroMode.focus:
        return const [Color(0xFF027DE0), Color(0xFF1CB0F6)];
      case PomodoroMode.shortBreak:
        return const [Color(0xFF02B886), Color(0xFF34D399)];
      case PomodoroMode.longBreak:
        return const [Color(0xFF4F46E5), Color(0xFF818CF8)];
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFE5FFFD),
      appBar: AppBar(
        backgroundColor: const Color(0xFFBBFFEE),
        elevation: 0,
        leading: IconButton(
          onPressed: Get.back,
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          color: const Color(0xFF0B1D28),
        ),
        title: Text(
          'Đồng hồ Pomodoro',
          style: TextStyle(
            color: const Color(0xFF0B1D28),
            fontSize: 20.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          Obx(
            () => IconButton(
              tooltip: controller.soundEnabled.value
                  ? 'Tắt âm báo'
                  : 'Bật âm báo',
              onPressed: controller.toggleSound,
              icon: Icon(
                controller.soundEnabled.value
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                color: const Color(0xFF0B1D28),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Tùy chỉnh thời gian',
            onPressed: () => _showCustomizeDialog(context),
            icon: const Icon(
              Icons.tune_rounded,
              color: Color(0xFF0B1D28),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 18.h),
          child: Obx(() {
            final currentMode = controller.mode.value;
            final accent = _accentFor(currentMode);
            final gradient = _gradientFor(currentMode);

            return Column(
              children: [
                // Mode selector tabs
                _buildModeSelector(currentMode, accent),
                SizedBox(height: 22.h),

                // Main timer card with circular progress ring & mascot
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(
                    horizontal: 20.w,
                    vertical: 22.h,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28.r),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.25),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.12),
                        blurRadius: 18.r,
                        offset: Offset(0, 8.h),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      // Circular timer ring
                      SizedBox(
                        width: 230.w,
                        height: 230.w,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CustomPaint(
                              size: Size(230.w, 230.w),
                              painter: _TimerRingPainter(
                                progress: controller.progress,
                                trackColor: accent.withValues(alpha: 0.14),
                                progressColor: accent,
                                strokeWidth: 14.w,
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Image.asset(
                                  controller.mascotAsset,
                                  height: 62.h,
                                  errorBuilder: (_, __, ___) => Icon(
                                    Icons.timer_rounded,
                                    size: 48.sp,
                                    color: accent,
                                  ),
                                ),
                                SizedBox(height: 6.h),
                                Text(
                                  controller.formattedTime,
                                  style: TextStyle(
                                    fontSize: 42.sp,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF0B1D28),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                SizedBox(height: 2.h),
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 10.w,
                                    vertical: 3.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12.r),
                                  ),
                                  child: Text(
                                    controller.modeTitle,
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 14.h),

                      Text(
                        controller.modeSubtitle,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.sp,
                          color: const Color(0xFF5A6B78),
                        ),
                      ),
                      SizedBox(height: 14.h),

                      // 4-session cycle progress indicator
                      _buildCycleIndicator(accent),
                      SizedBox(height: 22.h),

                      // Controls: Reset | Start/Pause | Skip
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _buildSecondaryControlButton(
                            icon: Icons.refresh_rounded,
                            tooltip: 'Đặt lại',
                            onTap: controller.resetTimer,
                          ),
                          SizedBox(width: 18.w),
                          GestureDetector(
                            onTap: controller.toggleTimer,
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 34.w,
                                vertical: 14.h,
                              ),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: gradient),
                                borderRadius: BorderRadius.circular(28.r),
                                boxShadow: [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.35),
                                    blurRadius: 12.r,
                                    offset: Offset(0, 6.h),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    controller.isRunning.value
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 26.sp,
                                  ),
                                  SizedBox(width: 6.w),
                                  Text(
                                    controller.isRunning.value
                                        ? 'Tạm dừng'
                                        : 'Bắt đầu',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16.sp,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SizedBox(width: 18.w),
                          _buildSecondaryControlButton(
                            icon: Icons.skip_next_rounded,
                            tooltip: 'Chuyển phiên',
                            onTap: controller.skipPhase,
                          ),
                        ],
                      ),

                      // Quick focus duration presets
                      if (currentMode == PomodoroMode.focus) ...[
                        SizedBox(height: 18.h),
                        Wrap(
                          spacing: 8.w,
                          runSpacing: 8.h,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final mins in const [15, 25, 45])
                              _buildPresetChip(
                                label: '$mins phút',
                                selected: controller.focusMinutes.value == mins,
                                accent: accent,
                                onTap: () => controller.setFocusPreset(mins),
                              ),
                            _buildPresetChip(
                              label: 'Tùy chỉnh',
                              selected: ![15, 25, 45]
                                  .contains(controller.focusMinutes.value),
                              accent: accent,
                              onTap: () => _showCustomizeDialog(context),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                SizedBox(height: 18.h),

                // Daily & lifetime focus stats card
                _buildStatsCard(),

                SizedBox(height: 16.h),

                // Study companion CTA card (timer keeps ticking in background!)
                _buildQuickStudyCard(accent),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _buildModeSelector(PomodoroMode currentMode, Color accent) {
    const tabs = [
      (PomodoroMode.focus, 'Tập trung'),
      (PomodoroMode.shortBreak, 'Nghỉ ngắn'),
      (PomodoroMode.longBreak, 'Nghỉ dài'),
    ];

    return Container(
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: const Color(0xFFB4DBF4), width: 1.5),
      ),
      child: Row(
        children: tabs.map((entry) {
          final isSelected = currentMode == entry.$1;
          return Expanded(
            child: GestureDetector(
              onTap: () => controller.switchMode(entry.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.symmetric(vertical: 10.h),
                decoration: BoxDecoration(
                  color: isSelected ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(14.r),
                ),
                child: Text(
                  entry.$2,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? Colors.white : const Color(0xFF475569),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildCycleIndicator(Color accent) {
    final completed = controller.cycleFocusCount.value;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'Chu kỳ: ',
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF64748B),
          ),
        ),
        ...List.generate(PomodoroController.sessionsPerLongBreak, (index) {
          final filled = index < completed;
          return Container(
            width: 12.w,
            height: 12.w,
            margin: EdgeInsets.symmetric(horizontal: 4.w),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled ? accent : accent.withValues(alpha: 0.16),
              border: Border.all(color: accent, width: 1.5),
            ),
          );
        }),
        SizedBox(width: 6.w),
        Text(
          '$completed/${PomodoroController.sessionsPerLongBreak}',
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w700,
            color: accent,
          ),
        ),
      ],
    );
  }

  Widget _buildSecondaryControlButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24.r),
        child: Container(
          width: 48.w,
          height: 48.w,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: Icon(
            icon,
            color: const Color(0xFF334155),
            size: 24.sp,
          ),
        ),
      ),
    );
  }

  Widget _buildPresetChip({
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(
            color: selected ? accent : const Color(0xFFCBD5E1),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? accent : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  Widget _buildStatsCard() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: const Color(0xFFB4DBF4), width: 1.5),
      ),
      child: Row(
        children: [
          _buildStatColumn(
            icon: Icons.local_fire_department_rounded,
            color: const Color(0xFFF59E0B),
            value: '${controller.todaySessions.value}',
            label: 'Phiên hôm nay',
          ),
          _buildVerticalDivider(),
          _buildStatColumn(
            icon: Icons.schedule_rounded,
            color: const Color(0xFF1CB0F6),
            value: '${controller.todayFocusMinutes.value}p',
            label: 'Tập trung hôm nay',
          ),
          _buildVerticalDivider(),
          _buildStatColumn(
            icon: Icons.workspace_premium_rounded,
            color: const Color(0xFF10B981),
            value: '${controller.totalSessions.value}',
            label: 'Tổng phiên',
          ),
        ],
      ),
    );
  }

  Widget _buildStatColumn({
    required IconData icon,
    required Color color,
    required String value,
    required String label,
  }) {
    return Expanded(
      child: Column(
        children: [
          Icon(icon, color: color, size: 22.sp),
          SizedBox(height: 4.h),
          Text(
            value,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0B1D28),
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.sp,
              color: const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerticalDivider() {
    return Container(
      width: 1,
      height: 42.h,
      color: const Color(0xFFE2E8F0),
    );
  }

  Widget _buildQuickStudyCard(Color accent) {
    return InkWell(
      onTap: controller.openVocabularyReview,
      borderRadius: BorderRadius.circular(20.r),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [Color(0xFFECFEFF), Color(0xFFD1FAE5)],
          ),
          borderRadius: BorderRadius.circular(20.r),
          border: Border.all(
            color: const Color(0xFF02D099).withValues(alpha: 0.45),
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(10.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14.r),
              ),
              child: Icon(
                Icons.style_rounded,
                color: accent,
                size: 24.sp,
              ),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ôn Flashcard trong lúc đếm giờ',
                    style: TextStyle(
                      fontSize: 14.5.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0B1D28),
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    'Đồng hồ vẫn chạy ngầm và tự báo chuông + thưởng XP khi hết giờ.',
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      color: const Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 16.sp,
              color: const Color(0xFF0E7490),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCustomizeDialog(BuildContext context) async {
    int tempFocus = controller.focusMinutes.value;
    int tempShort = controller.shortBreakMinutes.value;
    int tempLong = controller.longBreakMinutes.value;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            Widget buildSliderRow({
              required String title,
              required int value,
              required int min,
              required int max,
              required ValueChanged<int> onChanged,
            }) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        '$value phút',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1CB0F6),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: value.toDouble(),
                    min: min.toDouble(),
                    max: max.toDouble(),
                    divisions: max - min,
                    activeColor: const Color(0xFF1CB0F6),
                    onChanged: (v) => setState(() => onChanged(v.round())),
                  ),
                ],
              );
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: const Text(
                'Tùy chỉnh Pomodoro',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  buildSliderRow(
                    title: 'Thời gian tập trung',
                    value: tempFocus,
                    min: 1,
                    max: 60,
                    onChanged: (v) => tempFocus = v,
                  ),
                  buildSliderRow(
                    title: 'Nghỉ ngắn',
                    value: tempShort,
                    min: 1,
                    max: 15,
                    onChanged: (v) => tempShort = v,
                  ),
                  buildSliderRow(
                    title: 'Nghỉ dài (sau 4 phiên)',
                    value: tempLong,
                    min: 5,
                    max: 30,
                    onChanged: (v) => tempLong = v,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Hủy'),
                ),
                ElevatedButton(
                  onPressed: () {
                    controller.updateDurations(
                      focus: tempFocus,
                      shortBreak: tempShort,
                      longBreak: tempLong,
                    );
                    Navigator.of(ctx).pop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1CB0F6),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Lưu',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _TimerRingPainter extends CustomPainter {
  const _TimerRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);

    final sweepAngle = 2 * math.pi * progress.clamp(0.0, 1.0);
    if (sweepAngle > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweepAngle,
        false,
        progressPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TimerRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.progressColor != progressColor ||
        oldDelegate.trackColor != trackColor;
  }
}
