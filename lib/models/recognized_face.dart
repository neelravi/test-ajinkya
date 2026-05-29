import 'dart:ui';

import 'registered_face.dart';

/// A face located in the current frame together with its identification result.
class RecognizedFace {
  RecognizedFace({required this.boundingBox, required this.identification});

  final Rect boundingBox;
  final Identification identification;
}
