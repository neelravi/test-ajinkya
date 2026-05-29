import 'package:flutter/material.dart';

import '../models/recognized_face.dart';

/// Draws bounding boxes and identity labels over the camera preview.
///
/// [imageSize] is the size of the (upright) frame ML Kit analysed; boxes are
/// scaled from that space into the widget's [size]. Front-camera frames are
/// mirrored horizontally to match the preview.
class FacePainter extends CustomPainter {
  FacePainter({
    required this.faces,
    required this.imageSize,
    required this.mirror,
  });

  final List<RecognizedFace> faces;
  final Size imageSize;
  final bool mirror;

  @override
  void paint(Canvas canvas, Size size) {
    if (imageSize.isEmpty) return;
    final scaleX = size.width / imageSize.width;
    final scaleY = size.height / imageSize.height;

    for (final face in faces) {
      final box = face.boundingBox;
      var left = box.left * scaleX;
      var right = box.right * scaleX;
      final top = box.top * scaleY;
      final bottom = box.bottom * scaleY;

      if (mirror) {
        final mLeft = size.width - right;
        final mRight = size.width - left;
        left = mLeft;
        right = mRight;
      }

      final rect = Rect.fromLTRB(left, top, right, bottom);
      final known = face.identification.isKnown;
      final color = known ? Colors.greenAccent : Colors.redAccent;

      canvas.drawRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = color,
      );

      _drawLabel(canvas, rect, face, color);
    }
  }

  void _drawLabel(
    Canvas canvas,
    Rect rect,
    RecognizedFace face,
    Color color,
  ) {
    final id = face.identification;
    final text = id.isKnown
        ? '${id.name}  ${(1 - id.distance).clamp(0, 1).toStringAsFixed(2)}'
        : id.name;

    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final labelTop = (rect.top - tp.height - 6).clamp(0.0, double.infinity);
    final bg = Rect.fromLTWH(
      rect.left,
      labelTop,
      tp.width + 12,
      tp.height + 6,
    );
    canvas.drawRect(bg, Paint()..color = color);
    tp.paint(canvas, Offset(rect.left + 6, labelTop + 3));
  }

  @override
  bool shouldRepaint(covariant FacePainter old) =>
      old.faces != faces || old.imageSize != imageSize || old.mirror != mirror;
}
