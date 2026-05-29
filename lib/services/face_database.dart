import 'dart:math' as math;

import '../models/registered_face.dart';

/// In-memory gallery of enrolled faces with nearest-neighbour matching.
///
/// Embeddings are compared with cosine distance (1 - cosine similarity). A
/// detected face is considered a match only when the closest enrolled face is
/// within [threshold]; otherwise it is reported as unknown.
class FaceDatabase {
  FaceDatabase({this.threshold = 0.6});

  /// Maximum cosine distance for two embeddings to count as the same person.
  /// Tune for the model in use; ~0.6 works well for MobileFaceNet (192-d).
  final double threshold;

  final List<RegisteredFace> _faces = [];

  List<RegisteredFace> get faces => List.unmodifiable(_faces);

  bool get isEmpty => _faces.isEmpty;

  void register(String name, List<double> embedding) {
    _faces.add(RegisteredFace(name: name, embedding: embedding));
  }

  void remove(String name) {
    _faces.removeWhere((f) => f.name == name);
  }

  void clear() => _faces.clear();

  /// Returns the best match for [embedding], or [Identification.unknown] when
  /// no enrolled face is close enough.
  Identification identify(List<double> embedding) {
    var bestName = Identification.unknownLabel;
    var bestDistance = double.infinity;

    for (final face in _faces) {
      final d = _cosineDistance(embedding, face.embedding);
      if (d < bestDistance) {
        bestDistance = d;
        bestName = face.name;
      }
    }

    if (bestDistance > threshold) {
      return Identification.unknown(bestDistance);
    }
    return Identification(name: bestName, distance: bestDistance);
  }

  static double _cosineDistance(List<double> a, List<double> b) {
    if (a.length != b.length) return double.infinity;
    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    final denom = math.sqrt(normA) * math.sqrt(normB);
    if (denom == 0) return double.infinity;
    return 1.0 - (dot / denom);
  }
}
