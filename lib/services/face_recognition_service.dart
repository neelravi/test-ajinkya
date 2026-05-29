import 'dart:math' as math;
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../utils/image_converter.dart';

/// Runs the on-device face-recognition model (MobileFaceNet) to turn a face
/// crop into an embedding vector.
///
/// Expected model: 112x112x3 float input normalised to [-1, 1], producing a
/// 192-d L2-normalised embedding. Drop the file at
/// `assets/models/mobilefacenet.tflite`.
class FaceRecognitionService {
  FaceRecognitionService(
      {this.modelAsset = 'assets/models/mobilefacenet.tflite'});

  final String modelAsset;

  // Derived from the loaded model (defaults match MobileFaceNet).
  int _inputSize = 112;
  int _embeddingSize = 192;

  int get inputSize => _inputSize;
  int get embeddingSize => _embeddingSize;

  Interpreter? _interpreter;

  bool get isReady => _interpreter != null;

  Future<void> load() async {
    if (_interpreter != null) return;
    final interpreter = await Interpreter.fromAsset(
      modelAsset,
      options: InterpreterOptions()..threads = 2,
    );
    // Read actual tensor shapes so any compatible variant works:
    // input [1, H, W, 3], output [1, N].
    final inShape = interpreter.getInputTensor(0).shape;
    if (inShape.length == 4) _inputSize = inShape[1];
    final outShape = interpreter.getOutputTensor(0).shape;
    _embeddingSize = outShape.last;
    _interpreter = interpreter;
  }

  /// Detects → crops → embeds a single face from a streamed camera frame.
  ///
  /// [rotationDegrees] is the rotation applied to make the frame upright (the
  /// same value passed to ML Kit), so the [face] bounding box lines up with the
  /// rotated image.
  List<double>? embedFace(
    CameraImage frame,
    Rect boundingBox,
    int rotationDegrees,
  ) {
    final interpreter = _interpreter;
    if (interpreter == null) return null;

    var image = ImageConverter.fromCameraImage(frame);
    if (rotationDegrees != 0) {
      image = img.copyRotate(image, angle: rotationDegrees);
    }
    return embedFromImage(image, boundingBox);
  }

  /// Crops [boundingBox] out of an already-decoded, upright [image] and embeds
  /// it. Used for still photos picked from the gallery (apply EXIF orientation
  /// with [img.bakeOrientation] before calling so the box lines up).
  List<double>? embedFromImage(img.Image image, Rect boundingBox) {
    final interpreter = _interpreter;
    if (interpreter == null) return null;

    final crop = _cropToBox(image, boundingBox);
    if (crop == null) return null;

    final resized = img.copyResize(crop, width: inputSize, height: inputSize);
    return _runModel(interpreter, resized);
  }

  img.Image? _cropToBox(img.Image image, Rect box) {
    final x = box.left.round().clamp(0, image.width - 1);
    final y = box.top.round().clamp(0, image.height - 1);
    final w = box.width.round().clamp(1, image.width - x);
    final h = box.height.round().clamp(1, image.height - y);
    if (w < 8 || h < 8) return null;
    return img.copyCrop(image, x: x, y: y, width: w, height: h);
  }

  List<double> _runModel(Interpreter interpreter, img.Image face) {
    // [1, 112, 112, 3] normalised to [-1, 1].
    final input = List.generate(
      1,
      (_) => List.generate(
        inputSize,
        (y) => List.generate(inputSize, (x) {
          final p = face.getPixel(x, y);
          return [
            (p.r - 127.5) / 127.5,
            (p.g - 127.5) / 127.5,
            (p.b - 127.5) / 127.5,
          ];
        }),
      ),
    );

    final output =
        List.generate(1, (_) => List.filled(embeddingSize, 0.0));
    interpreter.run(input, output);
    return _l2Normalize(output.first);
  }

  static List<double> _l2Normalize(List<double> v) {
    var sum = 0.0;
    for (final x in v) {
      sum += x * x;
    }
    final norm = math.sqrt(sum);
    if (norm == 0) return v;
    return v.map((x) => x / norm).toList();
  }

  void dispose() {
    _interpreter?.close();
    _interpreter = null;
  }
}
