import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// Multimodal object detection & vocabulary enrichment powered by Google Gemini
/// Interactions API (`POST /v1/interactions`).
///
/// API key resolution priority:
/// 1. User-configured key saved locally via GetStorage (editable in Settings)
/// 2. Build-time `--dart-define=GEMINI_API_KEY=...` (e.g. GitHub Actions Secret)
class GeminiVisionService {
  GeminiVisionService._();
  static final GeminiVisionService instance = GeminiVisionService._();

  static const String _endpoint =
      'https://generativelanguage.googleapis.com/v1/interactions';
  static const String _apiRevision = '2026-05-20';

  static const String _buildTimeApiKey =
      String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');

  static const String _storageKeyApiKey = 'gemini_api_key';
  static const String _storageKeyEnabled = 'gemini_vision_enabled';
  static const String _storageKeyModel = 'gemini_vision_model';

  static const String defaultModel = 'gemini-3.5-flash-lite';

  static const List<String> supportedModels = [
    'gemini-3.5-flash-lite',
    'gemini-4-hydrogen',
    'gemini-3.1-flash-lite',
  ];

  static const List<String> allowedTopics = [
    'Động vật',
    'Thực phẩm',
    'Đồ vật',
    'Giao thông',
    'Thiên nhiên',
    'Công nghệ',
    'Giáo dục',
    'Y tế',
    'Thể thao',
    'Du lịch',
    'Khác',
  ];

  GetStorage? _safeBox() {
    try {
      return GetStorage();
    } catch (_) {
      return null;
    }
  }

  /// Effective API key: local user key overrides build-time key.
  String get apiKey {
    final stored = _safeBox()?.read<String>(_storageKeyApiKey)?.trim() ?? '';
    if (stored.isNotEmpty) return stored;
    return _buildTimeApiKey.trim();
  }

  bool get hasUserSavedKey {
    final stored = _safeBox()?.read<String>(_storageKeyApiKey)?.trim() ?? '';
    return stored.isNotEmpty;
  }

  bool get hasBuildTimeKey => _buildTimeApiKey.trim().isNotEmpty;

  bool get hasApiKey => apiKey.isNotEmpty;

  bool get isEnabled {
    final stored = _safeBox()?.read<bool>(_storageKeyEnabled);
    return stored ?? true;
  }

  String get selectedModel {
    final stored = _safeBox()?.read<String>(_storageKeyModel)?.trim() ?? '';
    if (supportedModels.contains(stored)) return stored;
    return defaultModel;
  }

  bool get canUseGemini => isEnabled && hasApiKey;

  Future<void> saveSettings({
    required String apiKey,
    required bool enabled,
    required String model,
  }) async {
    final box = _safeBox();
    if (box == null) return;

    final cleanedKey = apiKey.trim();
    if (cleanedKey.isEmpty) {
      await box.remove(_storageKeyApiKey);
    } else {
      await box.write(_storageKeyApiKey, cleanedKey);
    }
    await box.write(_storageKeyEnabled, enabled);
    await box.write(
      _storageKeyModel,
      supportedModels.contains(model) ? model : defaultModel,
    );
  }

  Future<void> clearSavedApiKey() async {
    final box = _safeBox();
    if (box == null) return;
    await box.remove(_storageKeyApiKey);
  }

  List<String> _modelCascade() {
    final primary = selectedModel;
    final cascade = <String>[primary];
    for (final m in supportedModels) {
      if (!cascade.contains(m)) {
        cascade.add(m);
      }
    }
    return cascade;
  }

  /// Tests the provided (or currently configured) Gemini API key & model.
  /// Automatically falls back to another supported model if the selected model
  /// is temporarily experiencing high demand (HTTP 503).
  Future<GeminiTestResult> testConnection({
    String? overrideApiKey,
    String? overrideModel,
  }) async {
    final key = (overrideApiKey ?? apiKey).trim();
    final preferredModel = (overrideModel ?? selectedModel).trim();

    if (key.isEmpty) {
      return const GeminiTestResult(
        ok: false,
        message: 'Chưa nhập Gemini API Key.',
      );
    }

    final modelsToTry = <String>[
      if (preferredModel.isNotEmpty) preferredModel,
      ...supportedModels.where((m) => m != preferredModel),
    ];

    String? lastErrorMessage;

    for (final model in modelsToTry) {
      try {
        final response = await http
            .post(
              Uri.parse(_endpoint),
              headers: {
                'x-goog-api-key': key,
                'Content-Type': 'application/json',
                'Api-Revision': _apiRevision,
              },
              body: jsonEncode({
                'model': model,
                'store': false,
                'input': 'Reply with OK.',
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode >= 200 && response.statusCode < 300) {
          if (model == preferredModel) {
            return GeminiTestResult(
              ok: true,
              message: 'Kết nối thành công với $model!',
            );
          }
          return GeminiTestResult(
            ok: true,
            message:
                'API Key hợp lệ! ($preferredModel đang cao tải, đã kết nối thành công qua $model.)',
          );
        }

        final errorDetail = _extractApiErrorMessage(response.body);
        if (response.statusCode == 400 ||
            response.statusCode == 401 ||
            response.statusCode == 403) {
          return GeminiTestResult(
            ok: false,
            message:
                'API Key không hợp lệ hoặc không có quyền (${response.statusCode}): $errorDetail',
          );
        }
        if (response.statusCode == 429) {
          lastErrorMessage =
              'Model $model tạm hết hạn mức (429). Đang thử model khác...';
          continue;
        }
        if (response.statusCode == 503) {
          lastErrorMessage = '$model đang cao tải (503).';
          continue;
        }
        lastErrorMessage = 'Lỗi Gemini API (${response.statusCode}): $errorDetail';
      } catch (e) {
        return GeminiTestResult(
          ok: false,
          message: 'Không thể kết nối mạng tới Gemini: $e',
        );
      }
    }

    return GeminiTestResult(
      ok: false,
      message: lastErrorMessage ?? 'Không thể kết nối tới Gemini API.',
    );
  }

  /// Detects prominent objects in [imageFile] using Gemini Vision and returns
  /// structured vocabulary cards (word, IPA, Vietnamese meaning, example,
  /// suggested topic) plus an annotated image with bounding boxes.
  Future<GeminiDetectionResult> detect(File imageFile) async {
    final key = apiKey;
    if (key.isEmpty) {
      throw const GeminiVisionException(
        'Chưa cấu hình Gemini API Key',
        isAuthError: true,
      );
    }

    final rawBytes = await imageFile.readAsBytes();
    final rawDecoded = img.decodeImage(rawBytes);
    if (rawDecoded == null) {
      throw const GeminiVisionException('Không thể đọc dữ liệu ảnh');
    }
    final decoded = img.bakeOrientation(rawDecoded);

    // Resize to max 768px for fast upload & lower token usage while preserving detail.
    final img.Image uploadImage = (decoded.width > 768 || decoded.height > 768)
        ? img.copyResize(
            decoded,
            width: decoded.width >= decoded.height ? 768 : null,
            height: decoded.height > decoded.width ? 768 : null,
          )
        : decoded;

    final jpegBytes = img.encodeJpg(uploadImage, quality: 82);
    final base64Image = base64Encode(jpegBytes);

    final cascade = _modelCascade();
    GeminiVisionException? lastError;

    for (final model in cascade) {
      try {
        debugPrint('✨ Calling Gemini Interactions API ($model)...');
        final items = await _requestObjects(
          apiKey: key,
          model: model,
          base64Image: base64Image,
        );

        final annotatedPath =
            await _drawAnnotations(decoded, items) ?? imageFile.path;

        return GeminiDetectionResult(
          items: items,
          annotatedImagePath: annotatedPath,
          modelUsed: model,
        );
      } on GeminiVisionException catch (e) {
        lastError = e;
        debugPrint('⚠️ Gemini ($model) failed: ${e.message}');
        // Don't retry other models if API key itself is invalid.
        if (e.isAuthError) rethrow;
      } catch (e) {
        lastError = GeminiVisionException('Lỗi kết nối Gemini ($model): $e');
        debugPrint('⚠️ Gemini ($model) error: $e');
      }
    }

    throw lastError ??
        const GeminiVisionException('Không thể nhận diện bằng Gemini API');
  }

  Future<List<GeminiDetectedItem>> _requestObjects({
    required String apiKey,
    required String model,
    required String base64Image,
  }) async {
    final topicsJoined = allowedTopics.join(', ');
    final prompt = '''
Identify up to 6 prominent, clearly visible physical objects or items in this photo that are useful for an English vocabulary learner (Vietnamese native speaker).
Rules:
- Use natural, everyday English singular nouns or short noun phrases in lowercase (e.g. "coffee mug", "laptop", "backpack", "potted plant", "eyeglasses").
- Avoid duplicates and avoid overly vague labels like "object", "thing", or "background".
- For each item provide:
  - word: English word/phrase (lowercase)
  - phonetic: Standard US English IPA wrapped in slashes (e.g. "/ˈkɒf.i mʌɡ/")
  - meaning_vi: Concise, accurate Vietnamese meaning
  - definition_en: One short, learner-friendly English definition
  - example: One simple, natural English example sentence matching the photo context
  - topic: Pick EXACTLY ONE topic from: $topicsJoined
  - box_2d: 2D bounding box [ymin, xmin, ymax, xmax] normalized to integers 0..1000
''';

    final requestBody = {
      'model': model,
      'store': false,
      'input': [
        {
          'type': 'user_input',
          'content': [
            {
              'type': 'text',
              'text': prompt,
            },
            {
              'type': 'image',
              'data': base64Image,
              'mime_type': 'image/jpeg',
            },
          ],
        },
      ],
      'response_format': {
        'type': 'text',
        'mime_type': 'application/json',
        'schema': {
          'type': 'object',
          'properties': {
            'items': {
              'type': 'array',
              'items': {
                'type': 'object',
                'properties': {
                  'word': {
                    'type': 'string',
                    'description':
                        'Common English singular noun or short noun phrase in lowercase.',
                  },
                  'phonetic': {
                    'type': 'string',
                    'description': 'US English IPA wrapped in slashes.',
                  },
                  'meaning_vi': {
                    'type': 'string',
                    'description': 'Concise Vietnamese meaning.',
                  },
                  'definition_en': {
                    'type': 'string',
                    'description': 'Short learner-friendly English definition.',
                  },
                  'example': {
                    'type': 'string',
                    'description':
                        'Simple natural English example sentence matching the photo.',
                  },
                  'topic': {
                    'type': 'string',
                    'description': 'Best matching Vietnamese topic.',
                  },
                  'box_2d': {
                    'type': 'array',
                    'items': {'type': 'integer'},
                    'description':
                        '2D bounding box [ymin, xmin, ymax, xmax] normalized 0-1000.',
                  },
                },
                'required': [
                  'word',
                  'phonetic',
                  'meaning_vi',
                  'definition_en',
                  'example',
                  'topic',
                  'box_2d',
                ],
              },
            },
          },
          'required': ['items'],
        },
      },
    };

    final response = await http
        .post(
          Uri.parse(_endpoint),
          headers: {
            'x-goog-api-key': apiKey,
            'Content-Type': 'application/json',
            'Api-Revision': _apiRevision,
          },
          body: jsonEncode(requestBody),
        )
        .timeout(const Duration(seconds: 22));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = _extractApiErrorMessage(response.body);
      final isAuth = response.statusCode == 401 || response.statusCode == 403;
      throw GeminiVisionException(
        'HTTP ${response.statusCode}: $detail',
        statusCode: response.statusCode,
        isAuthError: isAuth,
      );
    }

    final decodedJson = jsonDecode(utf8.decode(response.bodyBytes));
    if (decodedJson is! Map<String, dynamic>) {
      throw const GeminiVisionException('Phản hồi Gemini không hợp lệ');
    }

    return parseInteractionResponse(decodedJson);
  }

  /// Parses an Interactions API JSON response into deduplicated vocabulary items.
  @visibleForTesting
  List<GeminiDetectedItem> parseInteractionResponse(
    Map<String, dynamic> interaction,
  ) {
    final outputText = extractOutputText(interaction);
    if (outputText.isEmpty) {
      throw const GeminiVisionException('Gemini không trả về nội dung nhận diện');
    }

    final parsedPayload = _decodeJsonSafely(outputText);
    final rawItems = parsedPayload['items'];
    if (rawItems is! List) {
      return const [];
    }

    final seenWords = <String>{};
    final items = <GeminiDetectedItem>[];

    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final word = (raw['word'] ?? '').toString().trim().toLowerCase();
      if (word.isEmpty || !seenWords.add(word)) continue;

      final phonetic = (raw['phonetic'] ?? '').toString().trim();
      final meaningVi = (raw['meaning_vi'] ?? '').toString().trim();
      final definitionEn = (raw['definition_en'] ?? '').toString().trim();
      final example = (raw['example'] ?? '').toString().trim();
      final rawTopic = (raw['topic'] ?? '').toString().trim();
      final topic = allowedTopics.contains(rawTopic) ? rawTopic : 'Đồ vật';

      final box = _parseBox2d(raw['box_2d']);

      items.add(
        GeminiDetectedItem(
          word: word,
          phonetic: phonetic,
          meaningVi: meaningVi.isNotEmpty ? meaningVi : word,
          definitionEn: definitionEn.isNotEmpty ? definitionEn : meaningVi,
          example: example,
          topic: topic,
          box2d: box,
        ),
      );
    }

    return items;
  }

  /// Extracts combined text from the Interactions API `steps` array
  /// (`type == 'model_output'`), with fallback for older `outputs` shape.
  @visibleForTesting
  String extractOutputText(Map<String, dynamic> interaction) {
    final buffer = StringBuffer();

    final steps = interaction['steps'];
    if (steps is List) {
      for (final step in steps) {
        if (step is! Map) continue;
        if (step['type'] != 'model_output') continue;
        final content = step['content'];
        if (content is List) {
          for (final part in content) {
            if (part is Map && part['type'] == 'text') {
              final text = part['text']?.toString() ?? '';
              if (text.isNotEmpty) buffer.write(text);
            }
          }
        }
      }
    }

    if (buffer.isNotEmpty) {
      return buffer.toString().trim();
    }

    final outputs = interaction['outputs'];
    if (outputs is List) {
      for (final output in outputs) {
        if (output is Map && output['type'] == 'text') {
          final text = output['text']?.toString() ?? '';
          if (text.isNotEmpty) buffer.write(text);
        }
      }
    }

    return buffer.toString().trim();
  }

  Map<String, dynamic> _decodeJsonSafely(String rawText) {
    var cleaned = rawText.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }

    final decoded = jsonDecode(cleaned);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw const GeminiVisionException('JSON kết quả từ Gemini không đúng cấu trúc');
  }

  List<int>? _parseBox2d(dynamic rawBox) {
    if (rawBox is! List || rawBox.length != 4) return null;
    final parsed = <int>[];
    for (final v in rawBox) {
      if (v is num) {
        parsed.add(v.round().clamp(0, 1000));
      } else {
        final n = num.tryParse(v.toString());
        if (n == null) return null;
        parsed.add(n.round().clamp(0, 1000));
      }
    }
    // [ymin, xmin, ymax, xmax]
    if (parsed[2] <= parsed[0] || parsed[3] <= parsed[1]) return null;
    return parsed;
  }

  String _extractApiErrorMessage(String responseBody) {
    try {
      final json = jsonDecode(responseBody);
      if (json is Map) {
        final err = json['error'];
        if (err is Map && err['message'] != null) {
          return err['message'].toString();
        }
        if (json['message'] != null) {
          return json['message'].toString();
        }
      }
    } catch (_) {}
    if (responseBody.length > 160) {
      return responseBody.substring(0, 160);
    }
    return responseBody;
  }

  Future<String?> _drawAnnotations(
    img.Image source,
    List<GeminiDetectedItem> items,
  ) async {
    final withBoxes = items.where((e) => e.box2d != null).toList();
    if (withBoxes.isEmpty) return null;

    try {
      final canvas = img.Image.from(source);
      final palette = [
        img.ColorRgb8(28, 176, 246), // SnapLingua Cyan
        img.ColorRgb8(124, 92, 255), // Gemini Violet
        img.ColorRgb8(16, 185, 129), // Emerald
        img.ColorRgb8(245, 158, 11), // Amber
        img.ColorRgb8(236, 72, 153), // Pink
        img.ColorRgb8(59, 130, 246), // Blue
      ];
      final textColor = img.ColorRgb8(255, 255, 255);
      final thickness =
          max(3, (min(canvas.width, canvas.height) / 150).round());

      for (var i = 0; i < withBoxes.length && i < 8; i++) {
        final item = withBoxes[i];
        final box = item.box2d!;
        final color = palette[i % palette.length];

        // Gemini box_2d is [ymin, xmin, ymax, xmax] normalized 0..1000
        final y1 = ((box[0] / 1000.0) * canvas.height)
            .round()
            .clamp(0, canvas.height - 1);
        final x1 = ((box[1] / 1000.0) * canvas.width)
            .round()
            .clamp(0, canvas.width - 1);
        final y2 = ((box[2] / 1000.0) * canvas.height)
            .round()
            .clamp(0, canvas.height - 1);
        final x2 = ((box[3] / 1000.0) * canvas.width)
            .round()
            .clamp(0, canvas.width - 1);

        if (x2 <= x1 + 4 || y2 <= y1 + 4) continue;

        img.drawRect(
          canvas,
          x1: x1,
          y1: y1,
          x2: x2,
          y2: y2,
          color: color,
          thickness: thickness,
        );

        final label = _asciiSafeLabel(item.word);
        final labelTop = max(0, y1 - 30);
        final labelRight =
            min(canvas.width - 1, x1 + label.length * 13 + 16);
        img.fillRect(
          canvas,
          x1: x1,
          y1: labelTop,
          x2: labelRight,
          y2: min(canvas.height - 1, labelTop + 28),
          color: color,
        );
        img.drawString(
          canvas,
          label,
          font: img.arial24,
          x: x1 + 6,
          y: labelTop + 2,
          color: textColor,
        );
      }

      final tempDir = await getTemporaryDirectory();
      final outPath =
          '${tempDir.path}/gemini_detected_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(outPath).writeAsBytes(img.encodeJpg(canvas, quality: 88));
      return outPath;
    } catch (e) {
      debugPrint('⚠️ Could not draw Gemini bounding boxes: $e');
      return null;
    }
  }

  /// Bitmap font `img.arial24` supports printable ASCII characters.
  String _asciiSafeLabel(String input) {
    final cleaned = input.replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();
    return cleaned.isEmpty ? 'object' : cleaned;
  }
}

class GeminiDetectedItem {
  const GeminiDetectedItem({
    required this.word,
    required this.phonetic,
    required this.meaningVi,
    required this.definitionEn,
    required this.example,
    required this.topic,
    this.box2d,
  });

  final String word;
  final String phonetic;
  final String meaningVi;
  final String definitionEn;
  final String example;
  final String topic;

  /// `[ymin, xmin, ymax, xmax]` normalized to `0..1000`.
  final List<int>? box2d;

  Map<String, String> toWordDataMap() {
    return {
      'phonetic': phonetic,
      'meaning': meaningVi,
      'definition': definitionEn,
      'example': example,
      'topic': topic,
    };
  }
}

class GeminiDetectionResult {
  const GeminiDetectionResult({
    required this.items,
    required this.annotatedImagePath,
    required this.modelUsed,
  });

  final List<GeminiDetectedItem> items;
  final String annotatedImagePath;
  final String modelUsed;

  List<String> get words => items.map((e) => e.word).toList(growable: false);

  Map<String, Map<String, String>> toPreloadedWordData() {
    return {
      for (final item in items) item.word: item.toWordDataMap(),
    };
  }
}

class GeminiTestResult {
  const GeminiTestResult({
    required this.ok,
    required this.message,
  });

  final bool ok;
  final String message;
}

class GeminiVisionException implements Exception {
  const GeminiVisionException(
    this.message, {
    this.statusCode,
    this.isAuthError = false,
  });

  final String message;
  final int? statusCode;
  final bool isAuthError;

  @override
  String toString() => message;
}
