import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../data/services/learning_analytics_service.dart';
import '../controllers/analytics_dashboard_controller.dart';

class AnalyticsDashboardView extends GetView<AnalyticsDashboardController> {
  const AnalyticsDashboardView({super.key});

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
          'Phân tích hành vi học tập',
          style: TextStyle(
            color: const Color(0xFF0B1D28),
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          Obx(
            () => IconButton(
              tooltip: 'Đồng bộ Supabase',
              onPressed: controller.isSyncing.value ? null : controller.syncNow,
              icon: controller.isSyncing.value
                  ? SizedBox(
                      width: 18.w,
                      height: 18.w,
                      child: const CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      controller.isSupabaseConfigured
                          ? Icons.cloud_done_rounded
                          : Icons.cloud_upload_outlined,
                      color: const Color(0xFF059669),
                    ),
            ),
          ),
        ],
      ),
      body: Obx(() {
        if (controller.isLoading.value) {
          return const Center(child: CircularProgressIndicator());
        }

        final data = controller.snapshot.value;
        if (data == null) {
          return const Center(child: Text('Không tải được dữ liệu phân tích.'));
        }

        return RefreshIndicator(
          onRefresh: controller.loadAnalytics,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(16.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 4 KPI Cards
                _buildKpiGrid(data),
                SizedBox(height: 16.h),

                // Retention Curve LineChart
                _buildSectionCard(
                  title: 'Đường cong ghi nhớ (Retention Rate)',
                  subtitle:
                      'Tỷ lệ trả lời đúng theo ngày từ nhật ký hành vi ôn tập',
                  child: data.dailyRetention.isEmpty
                      ? _buildEmptyHint(
                          'Hãy ôn Flashcard hoặc Quiz và đánh giá mức độ nhớ để vẽ đường cong ghi nhớ!',
                        )
                      : _buildRetentionChart(data.dailyRetention),
                ),
                SizedBox(height: 16.h),

                // Peak Learning Window BarChart
                _buildSectionCard(
                  title: 'Khung giờ vàng (Peak Learning Window)',
                  subtitle:
                      'Hiệu suất ghi nhớ (%) theo 4 khung giờ: Sáng / Trưa / Chiều / Tối',
                  child: data.totalReviews == 0
                      ? _buildEmptyHint(
                          'Hệ thống sẽ tự nhận diện khung giờ học hiệu quả nhất của bạn sau vài lượt ôn.',
                        )
                      : _buildTimeWindowChart(data.timeWindows),
                ),
                SizedBox(height: 16.h),

                // Difficult Words List (Personal Difficulty Score)
                _buildDifficultWordsSection(data),
                SizedBox(height: 24.h),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildKpiGrid(PersonalAnalyticsSnapshot data) {
    final avgSec = (data.avgReactionMs / 1000.0).toStringAsFixed(1);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _KpiCard(
                icon: Icons.psychology_rounded,
                color: const Color(0xFF4F46E5),
                label: 'Tỷ lệ ghi nhớ',
                value: '${data.overallRetentionRate.toStringAsFixed(1)}%',
                sub: '${data.totalReviews} lượt ôn',
              ),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: _KpiCard(
                icon: Icons.speed_rounded,
                color: const Color(0xFF1CB0F6),
                label: 'Phản hồi TB',
                value: '${avgSec}s',
                sub: 'Tốc độ nhớ từ',
              ),
            ),
          ],
        ),
        SizedBox(height: 10.h),
        Row(
          children: [
            Expanded(
              child: _KpiCard(
                icon: Icons.wb_sunny_rounded,
                color: const Color(0xFFF59E0B),
                label: 'Khung giờ vàng',
                value: data.peakTimeSlotLabel,
                sub: 'Hiệu quả cao nhất',
              ),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: _KpiCard(
                icon: Icons.event_repeat_rounded,
                color: const Color(0xFF10B981),
                label: 'Cần ôn thích ứng',
                value: '${data.dueWordsCount} từ',
                sub: 'Trên ${data.trackedWordsCount} từ theo dõi',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSectionCard({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(color: const Color(0xFFB4DBF4), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15.5.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0B1D28),
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11.5.sp,
              color: const Color(0xFF64748B),
            ),
          ),
          SizedBox(height: 14.h),
          child,
        ],
      ),
    );
  }

  Widget _buildEmptyHint(String message) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 20.h),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14.r),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5.sp,
          color: const Color(0xFF64748B),
        ),
      ),
    );
  }

  Widget _buildRetentionChart(List<DailyRetentionPoint> points) {
    final spots = [
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].retentionRate),
    ];

    return SizedBox(
      height: 190.h,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: 100,
          gridData: FlGridData(
            show: true,
            horizontalInterval: 25,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => const FlLine(
              color: Color(0xFFE2E8F0),
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 25,
                reservedSize: 34.w,
                getTitlesWidget: (val, _) => Text(
                  '${val.toInt()}%',
                  style: TextStyle(
                    fontSize: 10.sp,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 1,
                reservedSize: 24.h,
                getTitlesWidget: (val, meta) {
                  final idx = val.toInt();
                  if (idx < 0 || idx >= points.length) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    axisSide: meta.axisSide,
                    child: Text(
                      points[idx].label,
                      style: TextStyle(
                        fontSize: 10.sp,
                        color: const Color(0xFF475569),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: points.length > 2,
              color: const Color(0xFF4F46E5),
              barWidth: 3,
              dotData: const FlDotData(show: true),
              belowBarData: BarAreaData(
                show: true,
                color: const Color(0xFF4F46E5).withValues(alpha: 0.14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimeWindowChart(List<TimeWindowStat> windows) {
    const colors = [
      Color(0xFFF59E0B),
      Color(0xFF10B981),
      Color(0xFF1CB0F6),
      Color(0xFF6366F1),
    ];

    return SizedBox(
      height: 185.h,
      child: BarChart(
        BarChartData(
          minY: 0,
          maxY: 100,
          gridData: FlGridData(
            show: true,
            horizontalInterval: 25,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => const FlLine(
              color: Color(0xFFE2E8F0),
              strokeWidth: 1,
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 25,
                reservedSize: 34.w,
                getTitlesWidget: (val, _) => Text(
                  '${val.toInt()}%',
                  style: TextStyle(
                    fontSize: 10.sp,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28.h,
                getTitlesWidget: (val, meta) {
                  final idx = val.toInt();
                  if (idx < 0 || idx >= windows.length) {
                    return const SizedBox.shrink();
                  }
                  final w = windows[idx];
                  return SideTitleWidget(
                    axisSide: meta.axisSide,
                    child: Text(
                      '${w.label} (${w.totalReviews})',
                      style: TextStyle(
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF334155),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < windows.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: windows[i].retentionRate,
                    color: colors[i % colors.length],
                    width: 26.w,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(8.r),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDifficultWordsSection(PersonalAnalyticsSnapshot data) {
    return _buildSectionCard(
      title: 'Danh sách từ khó nhớ (Personal Difficulty Score)',
      subtitle:
          'Xếp hạng dựa trên tỷ lệ sai (50%), tốc độ phản hồi (25%) và hệ số SM-2 (25%)',
      child: data.difficultWords.isEmpty
          ? _buildEmptyHint(
              'Chưa có từ nào được ghi nhận. Hãy vào Ôn tập Flashcard hoặc Quiz để bắt đầu!',
            )
          : Column(
              children: [
                ...data.difficultWords.take(8).map((item) {
                  final scoreColor = item.difficultyScore >= 60
                      ? const Color(0xFFEF4444)
                      : item.difficultyScore >= 35
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF10B981);
                  final sec = (item.avgReactionMs / 1000.0).toStringAsFixed(1);

                  return Container(
                    margin: EdgeInsets.only(bottom: 10.h),
                    padding: EdgeInsets.all(12.w),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14.r),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.word,
                                style: TextStyle(
                                  fontSize: 15.sp,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF0B1D28),
                                ),
                              ),
                            ),
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8.w,
                                vertical: 3.h,
                              ),
                              decoration: BoxDecoration(
                                color: scoreColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10.r),
                              ),
                              child: Text(
                                'Độ khó: ${item.difficultyScore.toStringAsFixed(0)}/100',
                                style: TextStyle(
                                  fontSize: 11.sp,
                                  fontWeight: FontWeight.w700,
                                  color: scoreColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (item.meaningVi.isNotEmpty) ...[
                          SizedBox(height: 2.h),
                          Text(
                            item.meaningVi,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              color: const Color(0xFF475569),
                            ),
                          ),
                        ],
                        SizedBox(height: 6.h),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6.r),
                          child: LinearProgressIndicator(
                            value: (item.difficultyScore / 100.0).clamp(0.0, 1.0),
                            minHeight: 6.h,
                            backgroundColor: const Color(0xFFE2E8F0),
                            valueColor: AlwaysStoppedAnimation(scoreColor),
                          ),
                        ),
                        SizedBox(height: 6.h),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Đúng ${item.correctCount} • Sai ${item.incorrectCount} • TB ${sec}s',
                              style: TextStyle(
                                fontSize: 11.sp,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            Text(
                              'Lịch ôn: +${item.intervalDays} ngày (EF ${item.easeFactor})',
                              style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF0E7490),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
                SizedBox(height: 6.h),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: controller.reviewDifficultWords,
                    icon: const Icon(Icons.bolt_rounded, color: Colors.white),
                    label: Text(
                      'Ôn ngay nhóm từ khó nhớ',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14.r),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.sub,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 19.sp),
              SizedBox(width: 6.w),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 8.h),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 20.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0B1D28),
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5.sp,
              color: const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}
