import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ProfilePhoto {
  static Future<Uint8List?> choose() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 320,
      maxHeight: 320,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    final buffer =
        await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes());
    final codec = await ui.instantiateImageCodecWithSize(buffer,
        getTargetSize: (width, height) => width >= height
            ? ui.TargetImageSize(width: width.clamp(1, 256))
            : ui.TargetImageSize(height: height.clamp(1, 256)));
    try {
      final frame = await codec.getNextFrame();
      try {
        final png =
            await frame.image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw const FormatException('Image illisible');
        return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<void> save(String id, Uint8List bytes) async {
    await SharedPreferencesAsync()
        .setString('profilePhoto.$id', base64Encode(bytes));
  }

  static Future<Uint8List?> read(String id) async {
    final value = await SharedPreferencesAsync().getString('profilePhoto.$id');
    return value == null ? null : base64Decode(value);
  }
}
