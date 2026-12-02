import 'package:get/get.dart';

import '../controllers/analytics_dashboard_controller.dart';

class AnalyticsDashboardBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut<AnalyticsDashboardController>(
      () => AnalyticsDashboardController(),
    );
  }
}
