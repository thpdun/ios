import 'package:get/get.dart';
import 'package:flutter/material.dart';

import '../../../data/services/auth_service.dart';
import '../../../data/services/gemini_vision_service.dart';
import '../../../data/services/learning_analytics_service.dart';
import '../../../routes/app_pages.dart';
import '../../analytics_dashboard/widgets/supabase_settings_sheet.dart';
import '../../camera_detection/widgets/gemini_settings_sheet.dart';
import '../../profile/controllers/profile_controller.dart';
import '../../../routes/app_pages.dart' as routes;

class ProfileSettingsController extends GetxController {
  ProfileSettingsController({AuthService? authService})
      : _authService = authService ?? AuthService.to;

  final AuthService _authService;
  final RxBool isProcessing = false.obs;
  final RxBool isGeminiActive = GeminiVisionService.instance.canUseGemini.obs;
  final RxBool isSupabaseActive =
      LearningAnalyticsService.instance.isSupabaseConfigured.obs;

  Future<void> openGeminiSettings() async {
    await GeminiSettingsSheet.show();
    isGeminiActive.value = GeminiVisionService.instance.canUseGemini;
  }

  void openAnalyticsDashboard() {
    Get.toNamed(Routes.analyticsDashboard);
  }

  Future<void> openSupabaseSettings() async {
    await SupabaseSettingsSheet.show();
    isSupabaseActive.value =
        LearningAnalyticsService.instance.isSupabaseConfigured;
  }

  Future<void> openAdminDashboard() async {
    final analytics = LearningAnalyticsService.instance;
    if (analytics.isAdminUnlocked) {
      Get.toNamed(Routes.adminDashboard);
      return;
    }

    final pinController = TextEditingController();
    final granted = await Get.dialog<bool>(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Xác thực Quản trị viên',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Nhập mã quản trị viên để truy cập bảng thống kê hệ thống & xuất dữ liệu CSV (mặc định: admin123):',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pinController,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'Nhập mã quản trị...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () {
              final ok = pinController.text.trim() == 'admin123';
              if (!ok) {
                Get.snackbar(
                  'Sai mã quản trị',
                  'Mã mặc định cho bản đồ án là: admin123',
                  snackPosition: SnackPosition.BOTTOM,
                );
                return;
              }
              Get.back(result: true);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0B1D28),
            ),
            child: const Text(
              'Mở trang Admin',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
    pinController.dispose();

    if (granted == true) {
      await analytics.setAdminUnlocked(true);
      Get.toNamed(Routes.adminDashboard);
    }
  }

  void openGoals() {
    Get.toNamed(Routes.profileGoal);
  }

  Future<void> openEditProfile() async {
    final result = await Get.toNamed(Routes.profileEdit);
    if (result == true && Get.isRegistered<ProfileController>()) {
      await Get.find<ProfileController>().loadProfile();
    }
  }

  Future<void> openChangePassword() async {
    final result = await Get.toNamed(Routes.profileChangePassword);
    if (result == true) {
      Get.snackbar(
        'Thành công',
        'Bạn đã đổi mật khẩu.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> openNotifications() async {
    await Get.toNamed(Routes.profileNotification);
  }

  void openGuide() {
    Get.toNamed(routes.Routes.profileGuide);
  }

  Future<void> logout() async {
    if (isProcessing.value) return;
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('Đăng xuất'),
        content: const Text('Bạn có chắc muốn đăng xuất khỏi Snaplingua?'),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE8505B),
            ),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    isProcessing.value = true;
    try {
      await _authService.logout();
      Get.offAllNamed(Routes.login);
      Get.snackbar(
        'Đăng xuất thành công',
        'Hẹn gặp lại bạn trong buổi học tiếp theo!',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Có lỗi xảy ra',
        'Không thể đăng xuất. Vui lòng thử lại.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isProcessing.value = false;
    }
  }
}
