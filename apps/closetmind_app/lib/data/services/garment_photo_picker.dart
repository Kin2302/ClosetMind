import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

enum PhotoSource { camera, gallery }

@immutable
class PickedPhoto {
  const PickedPhoto({
    required this.path,
    required this.bytes,
    required this.filename,
    required this.contentType,
  });

  final String path;
  final Uint8List bytes;
  final String filename;
  final MediaType contentType;
}

abstract class GarmentPhotoPicker {
  Future<PickedPhoto?> pick(PhotoSource source);
}

class DeviceGarmentPhotoPicker implements GarmentPhotoPicker {
  DeviceGarmentPhotoPicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<PickedPhoto?> pick(PhotoSource source) async {
    final xFile = await _picker.pickImage(
      source: source == PhotoSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 88,
    );
    if (xFile == null) return null;

    final bytes = await xFile.readAsBytes();
    if (bytes.isEmpty) return null;

    final name = xFile.name.trim().isNotEmpty ? xFile.name.trim() : 'garment.jpg';
    return PickedPhoto(
      path: xFile.path,
      bytes: bytes,
      filename: name,
      contentType: _inferMediaType(name, xFile.mimeType),
    );
  }

  static MediaType _inferMediaType(String filename, String? mimeType) {
    final mime = mimeType?.trim().toLowerCase();
    if (mime == 'image/png') return MediaType('image', 'png');
    if (mime == 'image/webp') return MediaType('image', 'webp');
    if (mime == 'image/jpeg' || mime == 'image/jpg') {
      return MediaType('image', 'jpeg');
    }

    final lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return MediaType('image', 'png');
    if (lower.endsWith('.webp')) return MediaType('image', 'webp');
    return MediaType('image', 'jpeg');
  }
}
