import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import '../../../routes/app_pages.dart';
import '../views/custom_camera_view.dart';
import '../../../data/services/gemini_vision_service.dart';
import '../../../data/services/on_device_detection_service.dart';

class CameraDetectionController extends GetxController {
  static CameraDetectionController get to => Get.find();

  final _image = Rxn<File>();
  final _isLoading = false.obs;
  final _loadingMessage = 'Đang xử lý & nhận diện vật thể...'.obs;
  final ImagePicker _picker = ImagePicker();

  File? get image => _image.value;
  bool get isLoading => _isLoading.value;

  /// Chụp ảnh từ camera với khung vuông
  Future<void> takePhoto() async {
    try {
      final result = await Get.to<String>(() => const CustomCameraView());

      if (result == null) {
        print('❌ Người dùng hủy chụp ảnh');
        return;
      }

      if (result == CustomCameraView.galleryResultTag) {
        await pickFromGallery();
        return;
      }

      print('📷 Đã chụp ảnh: $result');
      await _cropImageToSquare(result);
    } catch (e) {
      print('❌ Lỗi khi chụp ảnh: $e');
      _showError('Không thể chụp ảnh: $e');
    }
  }

  /// Chọn ảnh từ thư viện
  Future<void> pickFromGallery() async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1280,
        maxHeight: 1280,
      );

      if (pickedFile != null) {
        print('🖼️ Đã chọn ảnh: ${pickedFile.path}');
        await _cropImageToSquare(pickedFile.path);
      } else {
        print('❌ Người dùng hủy chọn ảnh');
      }
    } catch (e) {
      print('❌ Lỗi khi chọn ảnh: $e');
      _showError('Không thể chọn ảnh: $e');
    }
  }

  /// Crop ảnh thành hình vuông (fix hướng xoay EXIF của iPhone trước khi crop)
  Future<void> _cropImageToSquare(String imagePath) async {
    _showLoadingDialog('Đang xử lý & nhận diện vật thể...');
    _isLoading.value = true;

    try {
      print('✂️ Đang crop ảnh thành hình vuông...');

      final bytes = await File(imagePath).readAsBytes();
      final decoded = img.decodeImage(bytes);

      if (decoded == null) {
        _hideLoadingDialog();
        _showError('Không thể đọc ảnh');
        return;
      }

      // Fix EXIF orientation (rất quan trọng cho ảnh chụp bằng camera iPhone)
      final oriented = img.bakeOrientation(decoded);

      final size = oriented.width < oriented.height ? oriented.width : oriented.height;
      final x = (oriented.width - size) ~/ 2;
      final y = (oriented.height - size) ~/ 2;

      var cropped = img.copyCrop(oriented, x: x, y: y, width: size, height: size);
      if (cropped.width > 960) {
        cropped = img.copyResize(cropped, width: 960, height: 960);
      }

      final tempDir = await getTemporaryDirectory();
      final croppedPath =
          '${tempDir.path}/cropped_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final croppedFile = File(croppedPath);
      await croppedFile.writeAsBytes(img.encodeJpg(cropped, quality: 88));

      _image.value = croppedFile;
      print('✂️ Đã crop ảnh: $croppedPath');

      await _detectHybrid();
    } catch (e) {
      _hideLoadingDialog();
      print('❌ Lỗi khi xử lý ảnh: $e');
      _showError('Không thể xử lý ảnh: $e');
    } finally {
      _isLoading.value = false;
    }
  }

  Future<bool> _hasInternetForGemini() async {
    try {
      final result = await InternetAddress.lookup(
        'generativelanguage.googleapis.com',
      ).timeout(const Duration(seconds: 3));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Hybrid AI detection:
  /// 1. If Gemini API is enabled, has an API key, and device is online -> use Gemini Vision API.
  /// 2. Otherwise (offline, no key, or API error) -> seamlessly fall back to on-device YOLO TFLite.
  Future<void> _detectHybrid() async {
    if (_image.value == null) {
      _hideLoadingDialog();
      return;
    }

    String? fallbackNotice;
    final gemini = GeminiVisionService.instance;

    if (gemini.canUseGemini) {
      final online = await _hasInternetForGemini();
      if (online) {
        try {
          _loadingMessage.value = 'Đang nhận diện với Gemini AI...';
          final geminiResult = await gemini.detect(_image.value!);
          if (geminiResult.items.isNotEmpty) {
            _hideLoadingDialog();
            print(
              '✨ Gemini (${geminiResult.modelUsed}) nhận diện được ${geminiResult.words.length} từ: ${geminiResult.words}',
            );
            Get.toNamed(
              Routes.detectionResult,
              arguments: {
                'detectedImageUrl': geminiResult.annotatedImagePath,
                'words': geminiResult.words,
                'originalImage': _image.value,
                'preloadedWordData': geminiResult.toPreloadedWordData(),
                'detectionSource': 'Gemini AI (${geminiResult.modelUsed})',
                'isGemini': true,
              },
            );
            return;
          }
          fallbackNotice =
              'Gemini không thấy vật thể rõ nét, đã tự chuyển sang YOLO Offline.';
        } on GeminiVisionException catch (e) {
          print('⚠️ Gemini Vision thất bại, chuyển sang YOLO Offline: ${e.message}');
          fallbackNotice = e.isAuthError
              ? 'Gemini API Key chưa hợp lệ — đang dùng YOLO Offline.'
              : 'Gemini tạm bận/lỗi mạng — đã tự chuyển sang YOLO Offline.';
        } catch (e) {
          print('⚠️ Lỗi Gemini Vision, chuyển sang YOLO Offline: $e');
          fallbackNotice =
              'Không gọi được Gemini API — đã tự chuyển sang YOLO Offline.';
        }
      } else {
        fallbackNotice = 'Không có mạng — đang dùng YOLO Offline trên thiết bị.';
      }
    }

    await _detectOnDevice(fallbackNotice: fallbackNotice);
  }

  /// Nhận diện trực tiếp trên thiết bị bằng model TFLite đóng gói sẵn (không cần server ngoài)
  Future<void> _detectOnDevice({String? fallbackNotice}) async {
    if (_image.value == null) {
      _hideLoadingDialog();
      return;
    }

    try {
      _loadingMessage.value = 'Đang chạy YOLO Offline trên máy...';
      print('⚡ Đang chạy YOLO on-device...');
      final result = await OnDeviceDetectionService.instance.detect(_image.value!);
      _hideLoadingDialog();

      if (result.detections.isEmpty) {
        _showError(
          'Không phát hiện được vật thể quen thuộc nào. Hãy chụp gần, đủ sáng hơn hoặc bật Gemini AI trong Cài đặt để nhận diện mọi đồ vật.',
        );
        return;
      }

      final detectedWords = <String>{
        for (final d in result.detections) d.label.trim(),
      }..removeWhere((w) => w.isEmpty);

      if (detectedWords.isEmpty) {
        _showError('Không phát hiện được đối tượng nào');
        return;
      }

      print('✅ On-device YOLO nhận diện được ${detectedWords.length} từ: $detectedWords');

      Get.toNamed(
        Routes.detectionResult,
        arguments: {
          'detectedImageUrl': result.annotatedImagePath,
          'words': detectedWords.toList(),
          'originalImage': _image.value,
          'detectionSource': 'YOLO Offline',
          'isGemini': false,
          if (fallbackNotice != null) 'fallbackNotice': fallbackNotice,
        },
      );
    } catch (e) {
      _hideLoadingDialog();
      print('❌ Lỗi nhận diện on-device: $e');
      _showError('Không thể nhận diện: $e');
    }
  }

  void _showLoadingDialog(String message) {
    _loadingMessage.value = message;
    if (Get.isDialogOpen == true) return;
    Get.dialog(
      PopScope(
        canPop: false,
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Color(0xFF1CB0F6)),
                  const SizedBox(height: 16),
                  Obx(
                    () => Text(
                      _loadingMessage.value,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      barrierDismissible: false,
    );
  }

  void _hideLoadingDialog() {
    if (Get.isDialogOpen == true) {
      Get.back();
    }
  }

  void _showError(String message) {
    Get.snackbar(
      'Lỗi',
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.red,
      colorText: Colors.white,
      duration: const Duration(seconds: 4),
    );
  }
}
