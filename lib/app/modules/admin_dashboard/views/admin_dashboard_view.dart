import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../data/services/learning_analytics_service.dart';
import '../controllers/admin_dashboard_controller.dart';

class AdminDashboardView extends GetView<AdminDashboardController> {
  const AdminDashboardView({super.key});

  static const _errorLabels = {
    'none': 'Không lỗi',
    'wrong_label': 'Sai nhãn vật thể',
    'missed_object': 'Bỏ sót vật thể',
    'poor_lighting': 'Thiếu ánh sáng',
    'wrong_meaning': 'Sai nghĩa/ví dụ',
    'other': 'Lỗi khác',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F9FF),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B1D28),
        elevation: 0,
        leading: IconButton(
          onPressed: Get.back,
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          color: Colors.white,
        ),
        title: Text(
          'Quản trị hệ thống (Admin)',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Cấu hình Supabase',
            onPressed: controller.openSupabaseConfig,
            icon: const Icon(Icons.storage_rounded, color: Colors.white),
          ),
          Obx(
            () => IconButton(
              tooltip: 'Đồng bộ dữ liệu',
              onPressed: controller.isSyncing.value ? null : controller.syncNow,
              icon: controller.isSyncing.value
                  ? SizedBox(
                      width: 18.w,
                      height: 18.w,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.sync_rounded, color: Colors.white),
            ),
          ),
        ],
      ),
      body: Obx(() {
        if (controller.isLoading.value) {
          return const Center(child: CircularProgressIndicator());
        }

        final data = controller.overview.value;
        if (data == null) {
          return const Center(child: Text('Không tải được báo cáo quản trị.'));
        }

        return RefreshIndicator(
          onRefresh: controller.loadOverview,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(16.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Relational DB connection status banner
                _buildSourceBanner(data),
                SizedBox(height: 16.h),

                // 6 System KPI Cards
                _buildSystemStatsGrid(data),
                SizedBox(height: 16.h),

                // CSV Export card for Chapter 3 Research Analysis
                _buildCsvExportCard(),
                SizedBox(height: 16.h),

                // AI Quality by Topic & Engine Table
                _buildTopicQualitySection(data),
                SizedBox(height: 16.h),

                // Error Breakdown
                _buildErrorBreakdownSection(data),
                SizedBox(height: 16.h),

                // Recent AI Feedback Logs
                _buildRecentFeedbackSection(data),
                SizedBox(height: 24.h),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildSourceBanner(AdminOverviewSnapshot data) {
    final isCloud = data.isCloudSource;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: isCloud ? const Color(0xFFECFDF5) : const Color(0xFFFFF7E6),
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(
          color: isCloud ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isCloud ? Icons.cloud_done_rounded : Icons.dns_rounded,
            color: isCloud ? const Color(0xFF059669) : const Color(0xFFB45309),
            size: 22.sp,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isCloud
                      ? 'Nguồn: Supabase PostgreSQL (Toàn hệ thống)'
                      : 'Nguồn: SQLite cục bộ trên thiết bị',
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: isCloud
                        ? const Color(0xFF065F46)
                        : const Color(0xFF92400E),
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  isCloud
                      ? 'Đang chờ đồng bộ: ${data.pendingLocalSyncCount} bản ghi'
                      : 'Chạm biểu tượng CSDL ở góc trên để kết nối Supabase PostgreSQL tổng hợp nhiều sinh viên.',
                  style: TextStyle(
                    fontSize: 11.sp,
                    color: const Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: controller.openSupabaseConfig,
            child: Text(
              'Cài đặt',
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color:
                    isCloud ? const Color(0xFF059669) : const Color(0xFFB45309),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSystemStatsGrid(AdminOverviewSnapshot data) {
    final avgSec = (data.avgReactionMs / 1000.0).toStringAsFixed(1);
    final items = [
      ('Sinh viên', '${data.totalUsers}', Icons.groups_rounded, const Color(0xFF4F46E5)),
      ('Thẻ ngữ cảnh', '${data.totalVocabCards}', Icons.style_rounded, const Color(0xFF1CB0F6)),
      ('Lượt ôn log', '${data.totalReviewLogs}', Icons.history_edu_rounded, const Color(0xFF0EA5E9)),
      (
        'Ghi nhớ TB',
        '${data.avgRetentionRate.toStringAsFixed(1)}%',
        Icons.trending_up_rounded,
        const Color(0xFF10B981),
      ),
      ('Phản hồi TB', '${avgSec}s', Icons.speed_rounded, const Color(0xFFF59E0B)),
      (
        'Chất lượng AI',
        '${data.avgAiAccuracyRating.toStringAsFixed(1)}/5★',
        Icons.auto_awesome_rounded,
        const Color(0xFFEC4899),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10.w,
        mainAxisSpacing: 10.h,
        childAspectRatio: 1.95,
      ),
      itemBuilder: (_, idx) {
        final item = items[idx];
        return Container(
          padding: EdgeInsets.all(12.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16.r),
            border: Border.all(color: item.$4.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(8.w),
                decoration: BoxDecoration(
                  color: item.$4.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Icon(item.$3, color: item.$4, size: 20.sp),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17.sp,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0B1D28),
                      ),
                    ),
                    Text(
                      item.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.sp,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCsvExportCard() {
    return _AdminSectionCard(
      title: 'Xuất dữ liệu thực nghiệm (CSV chuẩn Excel / SPSS)',
      subtitle: 'Xuất trực tiếp các bảng dữ liệu hành vi & đánh giá AI phục vụ Chương 3',
      child: Obx(() {
        final busy = controller.isExporting.value;
        return Column(
          children: [
            _CsvExportRow(
              icon: Icons.fact_check_rounded,
              color: const Color(0xFF4F46E5),
              title: 'review_logs.csv',
              subtitle: 'Nhật ký lượt ôn, thời gian phản hồi (ms), tự tin & khung giờ',
              busy: busy,
              onTap: () => controller.exportCsv('review_logs', 'review_logs'),
            ),
            SizedBox(height: 8.h),
            _CsvExportRow(
              icon: Icons.psychology_alt_rounded,
              color: const Color(0xFF1CB0F6),
              title: 'word_memory_states.csv',
              subtitle: 'Trạng thái SM-2, hệ số EF, khoảng ôn & Personal Difficulty Score',
              busy: busy,
              onTap: () => controller.exportCsv(
                'word_memory_states',
                'word_memory_states',
              ),
            ),
            SizedBox(height: 8.h),
            _CsvExportRow(
              icon: Icons.auto_awesome_rounded,
              color: const Color(0xFF10B981),
              title: 'ai_recognition_feedback.csv',
              subtitle: 'Bộ đánh giá chất lượng nhận diện ảnh (1–5★) & phân loại lỗi',
              busy: busy,
              onTap: () => controller.exportCsv(
                'ai_recognition_feedback',
                'ai_recognition_feedback',
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildTopicQualitySection(AdminOverviewSnapshot data) {
    return _AdminSectionCard(
      title: 'Hiệu năng nhận diện AI theo Chủ đề (Golden Dataset)',
      subtitle: 'Điểm chính xác vật thể & ngữ cảnh câu ví dụ (thang 1–5★)',
      child: data.topicAiStats.isEmpty
          ? const _AdminEmptyHint(
              'Chưa có mẫu đánh giá AI nào. Hãy chụp ảnh và bấm "Đánh giá độ chính xác AI" để ghi nhận mẫu.',
            )
          : Column(
              children: data.topicAiStats.map((row) {
                return Container(
                  margin: EdgeInsets.only(bottom: 8.h),
                  padding: EdgeInsets.all(10.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${row.topic} (${row.engine.toUpperCase()})',
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0B1D28),
                              ),
                            ),
                            Text(
                              '${row.sampleCount} mẫu • ${row.errorCount} ca có lỗi',
                              style: TextStyle(
                                fontSize: 11.sp,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Vật thể: ${row.avgAccuracyRating.toStringAsFixed(1)}★',
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFF59E0B),
                            ),
                          ),
                          Text(
                            'Ngữ cảnh: ${row.avgContextRating.toStringAsFixed(1)}★',
                            style: TextStyle(
                              fontSize: 11.sp,
                              color: const Color(0xFF0E7490),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildErrorBreakdownSection(AdminOverviewSnapshot data) {
    return _AdminSectionCard(
      title: 'Phân loại lỗi nhận diện hình ảnh',
      subtitle: 'Tổng hợp nguyên nhân lỗi phục vụ phân tích cải tiến',
      child: data.errorBreakdown.isEmpty
          ? const _AdminEmptyHint('Chưa có dữ liệu phân loại lỗi.')
          : Wrap(
              spacing: 8.w,
              runSpacing: 8.h,
              children: data.errorBreakdown.entries.map((entry) {
                final isNoError = entry.key == 'none';
                final label = _errorLabels[entry.key] ?? entry.key;
                return Container(
                  padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                  decoration: BoxDecoration(
                    color: isNoError
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(
                      color: isNoError
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF87171),
                    ),
                  ),
                  child: Text(
                    '$label: ${entry.value}',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      color: isNoError
                          ? const Color(0xFF065F46)
                          : const Color(0xFF991B1B),
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildRecentFeedbackSection(AdminOverviewSnapshot data) {
    return _AdminSectionCard(
      title: 'Nhật ký đánh giá AI gần nhất',
      subtitle: 'Hiển thị tối đa 20 mẫu mới nhất',
      child: data.recentFeedbacks.isEmpty
          ? const _AdminEmptyHint('Chưa có lượt đánh giá nào được ghi nhận.')
          : Column(
              children: data.recentFeedbacks.take(8).map((fb) {
                final errLabel = _errorLabels[fb.errorCategory] ?? fb.errorCategory;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    fb.detectedWordsCsv.isNotEmpty
                        ? fb.detectedWordsCsv
                        : '(Không có từ)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    '${fb.detectionEngine.toUpperCase()} • ${fb.primaryTopic} • $errLabel',
                    style: TextStyle(fontSize: 11.sp),
                  ),
                  trailing: Text(
                    '${fb.accuracyRating}★ / ${fb.contextRating}★',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFF59E0B),
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }
}

class _AdminSectionCard extends StatelessWidget {
  const _AdminSectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14.5.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0B1D28),
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11.sp,
              color: const Color(0xFF64748B),
            ),
          ),
          SizedBox(height: 12.h),
          child,
        ],
      ),
    );
  }
}

class _CsvExportRow extends StatelessWidget {
  const _CsvExportRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(14.r),
      child: Container(
        padding: EdgeInsets.all(12.w),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14.r),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22.sp),
            SizedBox(width: 10.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF0B1D28),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.sp,
                      color: const Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.download_rounded, color: color, size: 22.sp),
          ],
        ),
      ),
    );
  }
}

class _AdminEmptyHint extends StatelessWidget {
  const _AdminEmptyHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.sp, color: const Color(0xFF64748B)),
      ),
    );
  }
}
