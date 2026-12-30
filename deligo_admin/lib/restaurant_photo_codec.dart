import 'dart:typed_data';
import 'dart:ui' as ui;

/// Converts a user-selected local image to the existing database's PNG format.
/// Uses decoded FrameInfo dimensions (supported on Web) rather than
/// ImageDescriptor.encoded(...).width/height (unsupported on Web).
Future<Uint8List> prepareRestaurantPhoto(Uint8List bytes) async {
  if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
    throw const FormatException('input_size');
  }
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final width = image.width;
      final height = image.height;
      if (width < 1 || height < 1 ||
          width > 8000 || height > 8000 || width * height > 16000000) {
        throw const FormatException('input_dimensions');
      }

      // Always render to a bounded raster. This is also safe if a Web codec
      // ignores its targetWidth/targetHeight arguments.
      final longest = width > height ? width : height;
      for (final limit in [256, 192, 128]) {
        final scale = longest > limit ? limit / longest : 1.0;
        final w = (width * scale).round().clamp(1, limit).toInt();
        final h = (height * scale).round().clamp(1, limit).toInt();
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawImageRect(
          image,
          ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
          ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          ui.Paint()..filterQuality = ui.FilterQuality.medium,
        );
        final picture = recorder.endRecording();
        try {
          final raster = await picture.toImage(w, h);
          try {
            final data = await raster.toByteData(format: ui.ImageByteFormat.png);
            if (data != null &&
                data.lengthInBytes >= 33 &&
                data.lengthInBytes <= 230000) {
              final output = data.buffer.asUint8List(
                data.offsetInBytes, data.lengthInBytes,
              );
              const magic = [137, 80, 78, 71, 13, 10, 26, 10];
              for (var i = 0; i < magic.length; i++) {
                if (output[i] != magic[i]) {
                  throw const FormatException('png_encoding');
                }
              }
              final header = ByteData.sublistView(output);
              if (header.getUint32(16) != w ||
                  header.getUint32(20) != h) {
                throw const FormatException('png_dimensions');
              }
              return output;
            }
          } finally {
            raster.dispose();
          }
        } finally {
          picture.dispose();
        }
      }
      throw const FormatException('png_size');
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
