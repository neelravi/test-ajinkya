/// A person enrolled in the local face gallery, stored as a name plus the
/// embedding vector produced by the recognition model.
class RegisteredFace {
  RegisteredFace({required this.name, required this.embedding});

  final String name;
  final List<double> embedding;
}

/// Result of matching a detected face against the gallery.
class Identification {
  Identification({required this.name, required this.distance});

  final String name;
  final double distance;

  bool get isKnown => name != Identification.unknownLabel;

  static const String unknownLabel = 'Unknown';

  static Identification unknown(double distance) =>
      Identification(name: unknownLabel, distance: distance);
}
