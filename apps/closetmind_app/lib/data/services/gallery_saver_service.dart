import 'package:flutter/services.dart';

import 'closet_api_client.dart';

/// Saves a generated Try-On image to the device photo gallery.
abstract class GallerySaverService {
  Future<void> saveTryOnImage({
    required Uint8List bytes,
    required String filename,
    required String contentType,
  });
}

class MethodChannelGallerySaverService implements GallerySaverService {
  static const MethodChannel _channel = MethodChannel(
    'com.closetmind.app/gallery',
  );

  @override
  Future<void> saveTryOnImage({
    required Uint8List bytes,
    required String filename,
    required String contentType,
  }) async {
    if (bytes.isEmpty) {
      throw const ClosetApiException('Không có dữ liệu ảnh để lưu.');
    }
    try {
      await _channel.invokeMethod<bool>('saveImage', {
        'bytes': bytes,
        'filename': filename,
        'mimeType': contentType,
      });
    } on PlatformException {
      throw const ClosetApiException(
        'Không thể lưu ảnh vào Thư viện. Hãy kiểm tra bộ nhớ máy và thử lại.',
      );
    } on MissingPluginException {
      throw const ClosetApiException(
        'Thiết bị hiện tại chưa hỗ trợ lưu ảnh trực tiếp.',
      );
    }
  }
}
