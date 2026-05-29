import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;

/// Converts a [CameraImage] from the live stream into an [img.Image] that the
/// `image` package can crop and resize.
///
/// The camera stream is configured as nv21 on Android and bgra8888 on iOS, so
/// both arrive as a single plane. The returned image is in the raw sensor
/// orientation — rotate it with [img.copyRotate] to make it upright before
/// cropping against ML Kit bounding boxes.
class ImageConverter {
  static img.Image fromCameraImage(CameraImage image) {
    switch (image.format.group) {
      case ImageFormatGroup.bgra8888:
        return _fromBgra8888(image);
      case ImageFormatGroup.nv21:
        return _fromNv21(image);
      default:
        // yuv420 fallback (3-plane); covers devices that ignore the nv21 hint.
        return _fromYuv420(image);
    }
  }

  static img.Image _fromBgra8888(CameraImage image) {
    return img.Image.fromBytes(
      width: image.width,
      height: image.height,
      bytes: image.planes.first.bytes.buffer,
      order: img.ChannelOrder.bgra,
    );
  }

  static img.Image _fromNv21(CameraImage image) {
    final width = image.width;
    final height = image.height;
    final bytes = image.planes.first.bytes;
    final out = img.Image(width: width, height: height);
    final frameSize = width * height;

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final yp = bytes[y * width + x];
        final uvIndex = frameSize + (y >> 1) * width + (x & ~1);
        final v = bytes[uvIndex];
        final u = bytes[uvIndex + 1];
        out.setPixelRgb(x, y, _r(yp, v), _g(yp, u, v), _b(yp, u));
      }
    }
    return out;
  }

  static img.Image _fromYuv420(CameraImage image) {
    final width = image.width;
    final height = image.height;
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final uvRowStride = uPlane.bytesPerRow;
    final uvPixelStride = uPlane.bytesPerPixel ?? 1;
    final out = img.Image(width: width, height: height);

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final uvIndex = uvPixelStride * (x >> 1) + uvRowStride * (y >> 1);
        final yp = yPlane.bytes[y * yPlane.bytesPerRow + x];
        final u = uPlane.bytes[uvIndex];
        final v = vPlane.bytes[uvIndex];
        out.setPixelRgb(x, y, _r(yp, v), _g(yp, u, v), _b(yp, u));
      }
    }
    return out;
  }

  static int _r(int y, int v) => (y + 1.370705 * (v - 128)).round().clamp(0, 255);
  static int _g(int y, int u, int v) =>
      (y - 0.337633 * (u - 128) - 0.698001 * (v - 128)).round().clamp(0, 255);
  static int _b(int y, int u) => (y + 1.732446 * (u - 128)).round().clamp(0, 255);
}
