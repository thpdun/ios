import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/services/gemini_vision_service.dart';

/// Bottom sheet allowing the user to configure Google Gemini Vision API
/// (API key, Hybrid on/off toggle, model selection, and live connection test).
class GeminiSettingsSheet extends StatefulWidget {
  const GeminiSettingsSheet({super.key});

  static Future<bool?> show() {
    return Get.bottomSheet<bool>(
      const GeminiSettingsSheet(),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  @override
  State<GeminiSettingsSheet> createState() => _GeminiSettingsSheetState();
}

class _GeminiSettingsSheetState extends State<GeminiSettingsSheet> {
  final _service = GeminiVisionService.instance;
  late final TextEditingController _apiKeyController;
  late bool _enabled;
  late String _selectedModel;
  bool _obscureKey = true;
  bool _isTesting = false;
  bool _isSaving = false;
  GeminiTestResult? _testResult;

  static const _modelDescriptions = {
    'gemini-3.5-flash-lite': 'Mặc định — Siêu nhanh, ổn định & tiết kiệm hạn mức',
    'gemini-4-hydrogen': 'Thông minh & phân tích ngữ cảnh chuyên sâu',
    'gemini-3.1-flash-lite': 'Nhẹ & dự phòng ổn định cao',
  };

  @override
  void initState() {
    super.initState();
    _apiKeyController = TextEditingController(
      text: _service.hasUserSavedKey ? _service.apiKey : '',
    );
    _enabled = _service.isEnabled;
    _selectedModel = _service.selectedModel;
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    super.dispose();
  }

  String get _effectivePreviewKey {
    final typed = _apiKeyController.text.trim();
    if (typed.isNotEmpty) return typed;
    return _service.hasBuildTimeKey ? _service.apiKey : '';
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final pasted = data?.text?.trim() ?? '';
    if (pasted.isEmpty) {
      Get.snackbar(
        'Thông báo',
        'Clipboard đang trống.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    setState(() {
      _apiKeyController.text = pasted;
      _testResult = null;
    });
  }

  Future<void> _openAiStudio() async {
    final uri = Uri.parse('https://aistudio.google.com/apikey');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      Get.snackbar(
        'Hướng dẫn',
        'Hãy mở trình duyệt và truy cập: https://aistudio.google.com/apikey',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> _testConnection() async {
    if (_isTesting) return;
    setState(() {
      _isTesting = true;
      _testResult = null;
    });

    final result = await _service.testConnection(
      overrideApiKey: _effectivePreviewKey,
      overrideModel: _selectedModel,
    );

    if (!mounted) return;
    setState(() {
      _isTesting = false;
      _testResult = result;
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    await _service.saveSettings(
      apiKey: _apiKeyController.text,
      enabled: _enabled,
      model: _selectedModel,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);
    Get.back(result: true);

    final active = _service.canUseGemini;
    Get.snackbar(
      'Đã lưu cấu hình AI',
      active
          ? 'Đang bật chế độ Hybrid: có mạng dùng Gemini ($_selectedModel), mất mạng dùng YOLO Offline.'
          : 'Đang dùng chế độ YOLO Offline trên thiết bị.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: active
          ? const Color(0xFF4F46E5)
          : const Color(0xFF0E7490),
      colorText: Colors.white,
      duration: const Duration(seconds: 3),
    );
  }

  Future<void> _clearKey() async {
    await _service.clearSavedApiKey();
    if (!mounted) return;
    setState(() {
      _apiKeyController.clear();
      _testResult = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final hasEffectiveKey = _effectivePreviewKey.isNotEmpty;

    return Container(
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40.w,
                  height: 4.h,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4.r),
                  ),
                ),
              ),
              SizedBox(height: 16.h),

              // Header
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(10.w),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF4F46E5), Color(0xFF1CB0F6)],
                      ),
                      borderRadius: BorderRadius.circular(14.r),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: Colors.white,
                      size: 22.sp,
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nhận diện AI (Gemini + YOLO)',
                          style: TextStyle(
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0B1D28),
                          ),
                        ),
                        SizedBox(height: 2.h),
                        Text(
                          hasEffectiveKey && _enabled
                              ? 'Hybrid: Có mạng dùng Gemini • Mất mạng dùng YOLO'
                              : 'Đang dùng YOLO Offline (80 vật thể cơ bản)',
                          style: TextStyle(
                            fontSize: 12.sp,
                            color: const Color(0xFF5A6B78),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: 16.h),

              // Hybrid toggle card
              Container(
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3FAFF),
                  borderRadius: BorderRadius.circular(14.r),
                  border: Border.all(color: const Color(0xFFB4DBF4)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bật Google Gemini Vision',
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF0B1D28),
                            ),
                          ),
                          Text(
                            'Nhận diện hàng chục nghìn đồ vật, tự sinh IPA, nghĩa & câu ví dụ',
                            style: TextStyle(
                              fontSize: 11.5.sp,
                              color: const Color(0xFF5A6B78),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _enabled,
                      activeThumbColor: const Color(0xFF1CB0F6),
                      onChanged: (v) => setState(() => _enabled = v),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 16.h),

              // API Key field
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Google Gemini API Key',
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF0B1D28),
                    ),
                  ),
                  GestureDetector(
                    onTap: _openAiStudio,
                    child: Text(
                      'Lấy key miễn phí ↗',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1CB0F6),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8.h),
              TextField(
                controller: _apiKeyController,
                obscureText: _obscureKey,
                onChanged: (_) => setState(() => _testResult = null),
                decoration: InputDecoration(
                  hintText: _service.hasBuildTimeKey
                      ? 'Đã nhúng sẵn key khi build (nhập để ghi đè)'
                      : 'Dán API key (dạng AQ... hoặc AIza...)',
                  hintStyle: TextStyle(
                    fontSize: 13.sp,
                    color: Colors.grey.shade500,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 14.w,
                    vertical: 12.h,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                    borderSide: const BorderSide(
                      color: Color(0xFF1CB0F6),
                      width: 1.5,
                    ),
                  ),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Dán từ clipboard',
                        icon: Icon(
                          Icons.content_paste_rounded,
                          size: 19.sp,
                          color: const Color(0xFF1CB0F6),
                        ),
                        onPressed: _pasteFromClipboard,
                      ),
                      IconButton(
                        tooltip: _obscureKey ? 'Hiện key' : 'Ẩn key',
                        icon: Icon(
                          _obscureKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 19.sp,
                          color: Colors.grey.shade600,
                        ),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 6.h),
              Text(
                'Key chỉ lưu cục bộ trên máy bạn (không gửi lên GitHub hay máy chủ khác).',
                style: TextStyle(
                  fontSize: 11.sp,
                  color: Colors.grey.shade600,
                ),
              ),
              SizedBox(height: 16.h),

              // Model picker
              Text(
                'Chọn model Gemini',
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF0B1D28),
                ),
              ),
              SizedBox(height: 8.h),
              ...GeminiVisionService.supportedModels.map((model) {
                final selected = _selectedModel == model;
                return Padding(
                  padding: EdgeInsets.only(bottom: 8.h),
                  child: InkWell(
                    onTap: () => setState(() {
                      _selectedModel = model;
                      _testResult = null;
                    }),
                    borderRadius: BorderRadius.circular(12.r),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12.w,
                        vertical: 10.h,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? const Color(0xFFEEF2FF)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(12.r),
                        border: Border.all(
                          color: selected
                              ? const Color(0xFF4F46E5)
                              : Colors.grey.shade300,
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selected
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 20.sp,
                            color: selected
                                ? const Color(0xFF4F46E5)
                                : Colors.grey.shade400,
                          ),
                          SizedBox(width: 10.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  model,
                                  style: TextStyle(
                                    fontSize: 13.5.sp,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF0B1D28),
                                  ),
                                ),
                                Text(
                                  _modelDescriptions[model] ?? '',
                                  style: TextStyle(
                                    fontSize: 11.5.sp,
                                    color: const Color(0xFF5A6B78),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),

              // Test connection result banner
              if (_testResult != null) ...[
                SizedBox(height: 6.h),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(10.w),
                  decoration: BoxDecoration(
                    color: _testResult!.ok
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(
                      color: _testResult!.ok
                          ? const Color(0xFF10B981)
                          : const Color(0xFFEF4444),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _testResult!.ok
                            ? Icons.check_circle_rounded
                            : Icons.error_outline_rounded,
                        size: 18.sp,
                        color: _testResult!.ok
                            ? const Color(0xFF059669)
                            : const Color(0xFFDC2626),
                      ),
                      SizedBox(width: 8.w),
                      Expanded(
                        child: Text(
                          _testResult!.message,
                          style: TextStyle(
                            fontSize: 12.sp,
                            color: _testResult!.ok
                                ? const Color(0xFF065F46)
                                : const Color(0xFF991B1B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              SizedBox(height: 16.h),

              // Action buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isTesting ? null : _testConnection,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.symmetric(vertical: 12.h),
                        side: const BorderSide(color: Color(0xFF1CB0F6)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14.r),
                        ),
                      ),
                      child: _isTesting
                          ? SizedBox(
                              width: 18.w,
                              height: 18.w,
                              child: const CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF1CB0F6),
                              ),
                            )
                          : Text(
                              'Kiểm tra kết nối',
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF1CB0F6),
                              ),
                            ),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1CB0F6),
                        padding: EdgeInsets.symmetric(vertical: 12.h),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14.r),
                        ),
                      ),
                      child: _isSaving
                          ? SizedBox(
                              width: 18.w,
                              height: 18.w,
                              child: const CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'Lưu cấu hình',
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ],
              ),

              if (_service.hasUserSavedKey) ...[
                SizedBox(height: 6.h),
                Center(
                  child: TextButton(
                    onPressed: _clearKey,
                    child: Text(
                      'Xóa API Key đã lưu trên máy',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: const Color(0xFFE8505B),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
