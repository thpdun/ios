import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../data/services/learning_analytics_service.dart';
import '../../analytics_dashboard/widgets/supabase_settings_sheet.dart';

class AdminDashboardController extends GetxController {
  final _analytics = LearningAnalyticsService.instance;

  final RxBool isLoading = true.obs;
  final RxBool isSyncing = false.obs;
  final RxBool isExporting = false.obs;
  final Rxn<AdminOverviewSnapshot> overview = Rxn<AdminOverviewSnapshot>();

  bool get isSupabaseConfigured => _analytics.isSupabaseConfigured;

  @override
  void onInit() {
    super.onInit();
    loadOverview();
  }

  Future<void> loadOverview() async {
    isLoading.value = true;
    try {
      overview.value = await _analytics.getAdminOverview();
    } catch (e) {
      debugPrint('Admin loadOverview error: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> openSupabaseConfig() async {
    final saved = await SupabaseSettingsSheet.show();
    if (saved == true) {
      await loadOverview();
    }
  }

  Future<void> syncNow() async {
    if (!_analytics.isSupabaseConfigured) {
      await openSupabaseConfig();
      return;
    }
    isSyncing.value = true;
    try {
      final synced = await _analytics.syncPendingToSupabase();
      await loadOverview();
      Get.snackbar(
        'Đồng bộ hoàn tất',
        synced > 0
            ? 'Đã đẩy $synced bản ghi lên PostgreSQL Supabase.'
            : 'Tất cả bản ghi đã đồng bộ lên Supabase.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: const Color(0xFF059669),
        colorText: Colors.white,
      );
    } finally {
      isSyncing.value = false;
    }
  }

  Future<void> exportCsv(String tableName, String label) async {
    if (isExporting.value) return;
    isExporting.value = true;
    try {
      await _analytics.exportTableCsv(tableName: tableName);
    } catch (e) {
      Get.snackbar(
        'Không thể xuất CSV',
        'Lỗi khi xuất bảng $label: $e',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: const Color(0xFFE8505B),
        colorText: Colors.white,
      );
    } finally {
      isExporting.value = false;
    }
  }
}
