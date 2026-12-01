import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// On-device YOLO detector using TFLite models packaged in assets/ml_models/.
class OnDeviceDetectionService {
  OnDeviceDetectionService._();
  static final OnDeviceDetectionService instance = OnDeviceDetectionService._();

  static const _modelCandidates = [
    'assets/ml_models/yolo11n_float32.tflite',
    'assets/ml_models/yolov8n_float32.tflite',
    'assets/ml_models/yolo11n_float16.tflite',
    'assets/ml_models/yolov8n_float16.tflite',
  ];
  static const _labelsAsset = 'assets/ml_models/labels.txt';
  static const _confidenceThreshold = 0.25;
  static const _iouThreshold = 0.45;

  Interpreter? _interpreter;
  List<String>? _labels;
  String? _loadedModelAsset;

  String? get loadedModelAsset => _loadedModelAsset;

  Future<void> _ensureLoaded() async {
    if (_interpreter != null && _labels != null) return;

    _labels ??= await _loadLabels();

    for (final candidate in _modelCandidates) {
      final exists = await _assetExists(candidate);
      if (!exists) continue;
      try {
        final modelBytes = await rootBundle.load(candidate);
        final bytes = modelBytes.buffer.asUint8List(
          modelBytes.offsetInBytes,
          modelBytes.lengthInBytes,
        );
        _interpreter = Interpreter.fromBuffer(bytes);
        _loadedModelAsset = candidate;
        print('✅ YOLO TFLite model loaded: $candidate');
        break;
      } catch (e) {
        print('⚠️ TFLite model load failed for $candidate: $e');
      }
    }

    if (_interpreter == null) {
      print('⚠️ No TFLite model loaded (falling back to demo detections)');
    }
  }

  Future<List<String>> _loadLabels() async {
    try {
      if (await _assetExists(_labelsAsset)) {
        final raw = await rootBundle.loadString(_labelsAsset);
        final parsed = raw
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (e) {
      print('⚠️ Could not load labels file: $e');
    }

    return const [
      'person', 'bicycle', 'car', 'motorcycle', 'airplane', 'bus', 'train',
      'truck', 'boat', 'traffic light', 'fire hydrant', 'stop sign',
      'parking meter', 'bench', 'bird', 'cat', 'dog', 'horse', 'sheep',
      'cow', 'elephant', 'bear', 'zebra', 'giraffe', 'backpack', 'umbrella',
      'handbag', 'tie', 'suitcase', 'frisbee', 'skis', 'snowboard',
      'sports ball', 'kite', 'baseball bat', 'baseball glove', 'skateboard',
      'surfboard', 'tennis racket', 'bottle', 'wine glass', 'cup', 'fork',
      'knife', 'spoon', 'bowl', 'banana', 'apple', 'sandwich', 'orange',
      'broccoli', 'carrot', 'hot dog', 'pizza', 'donut', 'cake', 'chair',
      'couch', 'potted plant', 'bed', 'dining table', 'toilet', 'tv',
      'laptop', 'mouse', 'remote', 'keyboard', 'cell phone', 'microwave',
      'oven', 'toaster', 'sink', 'refrigerator', 'book', 'clock', 'vase',
      'scissors', 'teddy bear', 'hair drier', 'toothbrush',
    ];
  }

  Future<bool> _assetExists(String path) async {
    try {
      await rootBundle.load(path);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<DetectionResult> detect(File imageFile) async {
    await _ensureLoaded();

    if (_interpreter == null) {
      print('🎭 OnDevice detector using demo mode (no TFLite model loaded)');
      return DetectionResult(
        detections: _getDemoDetections(),
        annotatedImagePath: imageFile.path,
      );
    }

    final interpreter = _interpreter!;
    final imageBytes = await imageFile.readAsBytes();
    final rawDecoded = img.decodeImage(imageBytes);
    if (rawDecoded == null) {
      throw Exception('Không thể đọc ảnh');
    }
    final decoded = img.bakeOrientation(rawDecoded);

    final inputTensor = interpreter.getInputTensor(0);
    final inputShape = inputTensor.shape;
    if (inputShape.length != 4) {
      throw Exception('Model input shape không hợp lệ: $inputShape');
    }

    final bool isNchw = inputShape[1] == 3 && inputShape[3] != 3;
    final int inputHeight = isNchw ? inputShape[2] : inputShape[1];
    final int inputWidth = isNchw ? inputShape[3] : inputShape[2];

    try {
      interpreter.resizeInputTensor(0, inputShape);
      interpreter.allocateTensors();
    } catch (e) {
      print('⚠️ Could not resize/allocate tensors, using current shape: $e');
    }

    final inputBuffer = isNchw
        ? _preprocessNchw(decoded, inputWidth, inputHeight)
        : _preprocessNhwc(decoded, inputWidth, inputHeight);

    final outputShape = interpreter.getOutputTensor(0).shape;
    final outputBuffer = List.generate(
      outputShape[0],
      (_) => List.generate(
        outputShape[1],
        (_) => List<double>.filled(outputShape[2], 0.0),
      ),
    );

    interpreter.run(inputBuffer, outputBuffer);

    final detections = _postProcess(
      outputBuffer,
      outputShape,
      decoded.width,
      decoded.height,
      inputWidth,
      inputHeight,
    );

    final annotatedPath = await _drawAnnotations(decoded, detections) ?? imageFile.path;

    return DetectionResult(
      detections: detections,
      annotatedImagePath: annotatedPath,
    );
  }

  /// NHWC float32 [1, H, W, 3]
  List<List<List<List<double>>>> _preprocessNhwc(
    img.Image image,
    int targetWidth,
    int targetHeight,
  ) {
    final resized = img.copyResize(image, width: targetWidth, height: targetHeight);

    return List.generate(
      1,
      (_) => List.generate(
        targetHeight,
        (y) => List.generate(
          targetWidth,
          (x) {
            final pixel = resized.getPixel(x, y);
            return [
              pixel.r / 255.0,
              pixel.g / 255.0,
              pixel.b / 255.0,
            ];
          },
        ),
      ),
    );
  }

  /// NCHW float32 [1, 3, H, W]
  List<List<List<List<double>>>> _preprocessNchw(
    img.Image image,
    int targetWidth,
    int targetHeight,
  ) {
    final resized = img.copyResize(image, width: targetWidth, height: targetHeight);

    return [
      [
        List.generate(
          targetHeight,
          (y) => List.generate(targetWidth, (x) => resized.getPixel(x, y).r / 255.0),
        ),
        List.generate(
          targetHeight,
          (y) => List.generate(targetWidth, (x) => resized.getPixel(x, y).g / 255.0),
        ),
        List.generate(
          targetHeight,
          (y) => List.generate(targetWidth, (x) => resized.getPixel(x, y).b / 255.0),
        ),
      ],
    ];
  }

  List<Detection> _postProcess(
    List<List<List<double>>> outputBuffer,
    List<int> shape,
    int originalWidth,
    int originalHeight,
    int inputWidth,
    int inputHeight,
  ) {
    if (shape.length != 3 || outputBuffer.isEmpty) return const [];

    final labels = _labels ?? const [];
    final batch = outputBuffer.first;
    final dim1 = shape[1];
    final dim2 = shape[2];
    final candidates = <Detection>[];

    // Case 1: End-to-end NMS-baked format [1, N, 6] => [x1, y1, x2, y2, conf, class_id]
    if (dim2 == 6) {
      for (var i = 0; i < dim1; i++) {
        final row = batch[i];
        final score = row[4];
        if (score < _confidenceThreshold) continue;
        final classId = row[5].round();
        if (classId < 0 || classId >= labels.length) continue;

        final isNormalized = row[2] <= 2.0 && row[3] <= 2.0;
        final sx = isNormalized ? originalWidth.toDouble() : originalWidth / inputWidth;
        final sy = isNormalized ? originalHeight.toDouble() : originalHeight / inputHeight;
        candidates.add(Detection(
          label: labels[classId],
          confidence: score,
          rect: Rect(
            left: (row[0] * sx).clamp(0.0, originalWidth.toDouble()),
            top: (row[1] * sy).clamp(0.0, originalHeight.toDouble()),
            right: (row[2] * sx).clamp(0.0, originalWidth.toDouble()),
            bottom: (row[3] * sy).clamp(0.0, originalHeight.toDouble()),
          ),
        ));
      }
      return _nonMaxSuppression(candidates);
    }

    // Case 2: Standard Ultralytics YOLOv8 / YOLO11 output:
    // either [1, 84, 8400] (channelsFirst = true) or [1, 8400, 84] (channelsFirst = false)
    final bool channelsFirst = dim1 < dim2;
    final int numDetections = channelsFirst ? dim2 : dim1;
    final int features = channelsFirst ? dim1 : dim2;

    if (features < 5) return const [];

    for (var i = 0; i < numDetections; i++) {
      final double cx = channelsFirst ? batch[0][i] : batch[i][0];
      final double cy = channelsFirst ? batch[1][i] : batch[i][1];
      final double w = channelsFirst ? batch[2][i] : batch[i][2];
      final double h = channelsFirst ? batch[3][i] : batch[i][3];

      var bestScore = 0.0;
      var bestClass = -1;
      for (var c = 4; c < features; c++) {
        final score = channelsFirst ? batch[c][i] : batch[i][c];
        if (score > bestScore) {
          bestScore = score;
          bestClass = c - 4;
        }
      }

      if (bestScore < _confidenceThreshold || bestClass < 0) continue;

      final bool isNormalized = w <= 2.0 && h <= 2.0 && cx <= 2.0 && cy <= 2.0;
      final double sx = isNormalized ? originalWidth.toDouble() : originalWidth / inputWidth;
      final double sy = isNormalized ? originalHeight.toDouble() : originalHeight / inputHeight;

      final rect = _convertToRect(cx, cy, w, h, sx, sy, originalWidth, originalHeight);
      final label = (bestClass >= 0 && bestClass < labels.length)
          ? labels[bestClass]
          : 'object_$bestClass';
      candidates.add(Detection(
        label: label,
        confidence: bestScore,
        rect: rect,
      ));
    }

    print('🔍 YOLO on-device found ${candidates.length} candidates');
    return _nonMaxSuppression(candidates);
  }

  Rect _convertToRect(
    double cx,
    double cy,
    double w,
    double h,
    double scaleX,
    double scaleY,
    int maxW,
    int maxH,
  ) {
    final left = ((cx - w / 2) * scaleX).clamp(0.0, maxW.toDouble());
    final top = ((cy - h / 2) * scaleY).clamp(0.0, maxH.toDouble());
    final right = ((cx + w / 2) * scaleX).clamp(0.0, maxW.toDouble());
    final bottom = ((cy + h / 2) * scaleY).clamp(0.0, maxH.toDouble());
    return Rect(left: left, top: top, right: right, bottom: bottom);
  }

  Future<String?> _drawAnnotations(
    img.Image source,
    List<Detection> detections,
  ) async {
    if (detections.isEmpty) return null;
    try {
      final canvas = img.Image.from(source);
      final boxColor = img.ColorRgb8(28, 176, 246);
      final textColor = img.ColorRgb8(255, 255, 255);
      final thickness = max(2, (min(canvas.width, canvas.height) / 160).round());

      for (final d in detections.take(10)) {
        final x1 = d.rect.left.round().clamp(0, canvas.width - 1);
        final y1 = d.rect.top.round().clamp(0, canvas.height - 1);
        final x2 = d.rect.right.round().clamp(0, canvas.width - 1);
        final y2 = d.rect.bottom.round().clamp(0, canvas.height - 1);
        if (x2 <= x1 || y2 <= y1) continue;

        img.drawRect(
          canvas,
          x1: x1,
          y1: y1,
          x2: x2,
          y2: y2,
          color: boxColor,
          thickness: thickness,
        );

        final text = '${d.label} ${(d.confidence * 100).round()}%';
        final labelTop = max(0, y1 - 28);
        final labelRight = min(canvas.width - 1, x1 + text.length * 13 + 12);
        img.fillRect(
          canvas,
          x1: x1,
          y1: labelTop,
          x2: labelRight,
          y2: min(canvas.height - 1, labelTop + 26),
          color: boxColor,
        );
        img.drawString(
          canvas,
          text,
          font: img.arial24,
          x: x1 + 6,
          y: labelTop + 2,
          color: textColor,
        );
      }

      final tempDir = await getTemporaryDirectory();
      final outPath =
          '${tempDir.path}/detected_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(outPath).writeAsBytes(img.encodeJpg(canvas, quality: 88));
      return outPath;
    } catch (e) {
      print('⚠️ Could not draw bounding boxes: $e');
      return null;
    }
  }

  List<Detection> _nonMaxSuppression(List<Detection> detections) {
    detections.sort((a, b) => b.confidence.compareTo(a.confidence));
    final result = <Detection>[];

    while (detections.isNotEmpty) {
      final best = detections.removeAt(0);
      result.add(best);
      detections.removeWhere(
        (d) =>
            d.label == best.label &&
            _iou(d.rect, best.rect) > _iouThreshold,
      );
    }
    return result;
  }

  double _iou(Rect a, Rect b) {
    final intersectLeft = max(a.left, b.left);
    final intersectTop = max(a.top, b.top);
    final intersectRight = min(a.right, b.right);
    final intersectBottom = min(a.bottom, b.bottom);

    final intersectArea =
        max(0.0, intersectRight - intersectLeft) *
        max(0.0, intersectBottom - intersectTop);

    final unionArea = a.area + b.area - intersectArea;
    if (unionArea <= 0) return 0;
    return intersectArea / unionArea;
  }

  List<Detection> _getDemoDetections() {
    return [
      Detection(
        label: 'person',
        confidence: 0.85,
        rect: const Rect(left: 100, top: 100, right: 200, bottom: 200),
      ),
      Detection(
        label: 'chair',
        confidence: 0.75,
        rect: const Rect(left: 250, top: 150, right: 350, bottom: 250),
      ),
      Detection(
        label: 'laptop',
        confidence: 0.65,
        rect: const Rect(left: 400, top: 200, right: 500, bottom: 300),
      ),
      Detection(
        label: 'book',
        confidence: 0.60,
        rect: const Rect(left: 150, top: 300, right: 250, bottom: 400),
      ),
    ];
  }
}

class DetectionResult {
  DetectionResult({
    required this.detections,
    required this.annotatedImagePath,
  });

  final List<Detection> detections;
  final String annotatedImagePath;
}

class Detection {
  Detection({
    required this.label,
    required this.confidence,
    required this.rect,
  });

  final String label;
  final double confidence;
  final Rect rect;
}

class Rect {
  const Rect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;
  double get area => max(0.0, width) * max(0.0, height);
}

class TensorBuffer {
  TensorBuffer(this.shape, this.buffer);
  final List<int> shape;
  final Float32List buffer;
}
