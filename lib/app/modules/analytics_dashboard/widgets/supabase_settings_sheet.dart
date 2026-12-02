import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../../../data/services/learning_analytics_service.dart';

/// Bottom sheet to configure Supabase PostgreSQL (Project URL & Anon Key),
/// test relational table connectivity, and sync local SQLite logs to cloud.
class SupabaseSettingsSheet extends StatefulWidget {
  const SupabaseSettingsSheet({super.key});

  static Future<bool?> show() {
    return Get.bottomSheet<bool>(
      const SupabaseSettingsSheet(),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  @override
  State<SupabaseSettingsSheet> createState() => _SupabaseSettingsSheetState();
}

class _SupabaseSettingsSheetState extends State<SupabaseSettingsSheet> {
  final _service = LearningAnalyticsService.instance;
  late final TextEditingController _urlController;
  late final TextEditingController _keyController;
  bool _obscureKey = true;
  bool _isTesting = false;
  bool _isSaving = false;
  SupabaseTestResult? _testResult;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: _service.supabaseUrl);
    _keyController = TextEditingController(text: _service.supabaseAnonKey);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _pasteInto(TextEditingController ctrl) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    setState(() {
      ctrl.text = text;
      _testResult = null;
    });
  }

  Future<void> _test() async {
    if (_isTesting) return;
    setState(() {
      _isTesting = true;
      _testResult = null;
    });
    final res = await _service.testSupabaseConnection(
      overrideUrl: _urlController.text,
      overrideAnonKey: _keyController.text,
    );
    if (!mounted) return;
    setState(() {
      _isTesting = false;
      _testResult = res;
    });
  }

  Future<void> _saveAndSync() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    await _service.saveSupabaseConfig(
      url: _urlController.text,
      anonKey: _keyController.text,
    );

    int synced = 0;
    if (_service.isSupabaseConfigured) {
      synced = await _service.syncPendingToSupabase();
    }

    if (!mounted) return;
    setState(() => _isSaving = false);
    Get.back(result: true);

    Get.snackbar(
      'Cơ sở dữ liệu Supabase',
      _service.isSupabaseConfigured
          ? 'Đã lưu cấu hình PostgreSQL và đồng bộ $synced bản ghi.'
          : 'Đã chuyển về chế độ lưu SQLite cục bộ trên thiết bị.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF059669),
      colorText: Colors.white,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(10.w),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(14.r),
                    ),
                    child: Icon(
                      Icons.storage_rounded,
                      color: const Color(0xFF059669),
                      size: 22.sp,
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CSDL Quan hệ (Supabase PostgreSQL)',
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF0B1D28),
                          ),
                        ),
                        SizedBox(height: 2.h),
                        Text(
                          'Đồng bộ bảng vocab_cards, review_logs, word_memory_states & ai_feedback',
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
              SizedBox(height: 16.h),

              Text(
                'Project URL',
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0B1D28),
                ),
              ),
              SizedBox(height: 6.h),
              TextField(
                controller: _urlController,
                onChanged: (_) => setState(() => _testResult = null),
                decoration: InputDecoration(
                  hintText: 'https://xxxxxxxx.supabase.co',
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 11.h,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  suffixIcon: IconButton(
                    icon: Icon(
                      Icons.content_paste_rounded,
                      size: 18.sp,
                      color: const Color(0xFF059669),
                    ),
                    onPressed: () => _pasteInto(_urlController),
                  ),
                ),
              ),
              SizedBox(height: 12.h),

              Text(
                'Anon / Publishable Key',
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0B1D28),
                ),
              ),
              SizedBox(height: 6.h),
              TextField(
                controller: _keyController,
                obscureText: _obscureKey,
                onChanged: (_) => setState(() => _testResult = null),
                decoration: InputDecoration(
                  hintText: 'eyJhbGciOi... hoặc sb_publishable_...',
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 11.h,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.content_paste_rounded,
                          size: 18.sp,
                          color: const Color(0xFF059669),
                        ),
                        onPressed: () => _pasteInto(_keyController),
                      ),
                      IconButton(
                        icon: Icon(
                          _obscureKey
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18.sp,
                          color: Colors.grey.shade600,
                        ),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 8.h),
              Text(
                'Lấy tại supabase.com → Project Settings → API. Nhớ chạy file docs/supabase_schema.sql trong SQL Editor để khởi tạo 6 bảng quan hệ.',
                style: TextStyle(
                  fontSize: 11.sp,
                  color: const Color(0xFF64748B),
                ),
              ),

              if (_testResult != null) ...[
                SizedBox(height: 12.h),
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

              SizedBox(height: 16.h),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isTesting ? null : _test,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.symmetric(vertical: 12.h),
                        side: const BorderSide(color: Color(0xFF059669)),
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
                                color: Color(0xFF059669),
                              ),
                            )
                          : Text(
                              'Kiểm tra kết nối',
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF059669),
                              ),
                            ),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _saveAndSync,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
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
                              'Lưu & Đồng bộ',
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
