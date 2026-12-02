import 'package:get/get.dart';

import '../controllers/pomodoro_controller.dart';

class PomodoroBinding extends Bindings {
  @override
  void dependencies() {
    if (!Get.isRegistered<PomodoroController>()) {
      Get.put<PomodoroController>(PomodoroController(), permanent: true);
    }
  }
}
