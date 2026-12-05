import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'closet_api_client.dart';

@immutable
class UploadedMedia {
  const UploadedMedia({required this.secureUrl, required this.publicId});

  final String secureUrl;
  final String publicId;
}

@immutable
class UploadSignature {
  const UploadSignature({
    required this.apiKey,
    required this.timestamp,
    required this.signature,
    required this.folder,
    required this.publicId,
    required this.fullPublicId,
    required this.allowedFormats,
    required this.uploadUrl,
    required this.maxUploadBytes,
    this.transformation,
    this.uploadPreset,
  });

  final String apiKey;
  final int timestamp;
  final String signature;
  final String folder;
  final String publicId;
  final String fullPublicId;
  final String allowedFormats;
  final String uploadUrl;
  final int maxUploadBytes;
  final String? transformation;
  final String? uploadPreset;

  factory UploadSignature.fromJson(Map<String, dynamic> json) {
    final uploadUrl = (json['uploadUrl'] as String?)?.trim() ?? '';
    final signature = (json['signature'] as String?)?.trim() ?? '';
    final apiKey = (json['apiKey'] as String?)?.trim() ?? '';
    final folder = (json['folder'] as String?)?.trim() ?? '';
    final publicId = (json['publicId'] as String?)?.trim() ?? '';
    final fullPublicId =
        (json['fullPublicId'] as String?)?.trim() ?? '$folder/$publicId';
    final allowedFormats =
        (json['allowedFormats'] as String?)?.trim() ?? 'jpg,jpeg,png,webp';
    final timestamp = (json['timestamp'] as num?)?.toInt() ?? 0;
    final maxUploadBytes =
        (json['maxUploadBytes'] as num?)?.toInt() ?? (6 * 1024 * 1024);
    final transformation = (json['transformation'] as String?)?.trim();
    final uploadPreset = (json['uploadPreset'] as String?)?.trim();

    if (uploadUrl.isEmpty ||
        signature.isEmpty ||
        apiKey.isEmpty ||
        folder.isEmpty ||
        publicId.isEmpty ||
        timestamp <= 0) {
      throw const ClosetApiException(
        'Chữ ký tải ảnh không hợp lệ. Vui lòng thử lại.',
      );
    }

    return UploadSignature(
      apiKey: apiKey,
      timestamp: timestamp,
      signature: signature,
      folder: folder,
      publicId: publicId,
      fullPublicId: fullPublicId,
      allowedFormats: allowedFormats,
      uploadUrl: uploadUrl,
      maxUploadBytes: maxUploadBytes,
      transformation: (transformation == null || transformation.isEmpty)
          ? null
          : transformation,
      uploadPreset: (uploadPreset == null || uploadPreset.isEmpty)
          ? null
          : uploadPreset,
    );
  }
}

/// Handles Cloudinary Signed Uploads and server-verified deletion via .NET 10 API.
abstract class MediaUploadService {
  Future<UploadedMedia> uploadGarmentImage({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  });

  Future<UploadedMedia> uploadTryOnResult({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  });

  Future<bool> deleteMedia(String publicId);
}

class CloudinaryMediaService implements MediaUploadService {
  CloudinaryMediaService({
    required this._apiClient,
    http.Client? uploadClient,
    this._timeout = const Duration(seconds: 45),
  }) : _uploadClient = uploadClient ?? http.Client();

  final ClosetApiClient _apiClient;
  final http.Client _uploadClient;
  final Duration _timeout;

  @override
  Future<UploadedMedia> uploadGarmentImage({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  }) => _uploadWithPurpose(
    purpose: 'garments',
    bytes: bytes,
    filename: filename,
    contentType: contentType,
  );

  @override
  Future<UploadedMedia> uploadTryOnResult({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  }) => _uploadWithPurpose(
    purpose: 'tryon-results',
    bytes: bytes,
    filename: filename,
    contentType: contentType,
  );

  Future<UploadedMedia> _uploadWithPurpose({
    required String purpose,
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  }) async {
    if (bytes.isEmpty) {
      throw const ClosetApiException('Ảnh trống, vui lòng chọn ảnh khác.');
    }

    final sigJson = await _apiClient.postJson('/api/media/upload-signature', {
      'purpose': purpose,
    });
    final sig = UploadSignature.fromJson(sigJson);

    if (bytes.length > sig.maxUploadBytes) {
      final maxMb = (sig.maxUploadBytes / (1024 * 1024)).toStringAsFixed(1);
      throw ClosetApiException(
        'Ảnh vượt quá dung lượng cho phép ($maxMb MB). Vui lòng chọn ảnh nhẹ hơn.',
      );
    }

    try {
      final request = http.MultipartRequest('POST', Uri.parse(sig.uploadUrl))
        ..fields['api_key'] = sig.apiKey
        ..fields['timestamp'] = sig.timestamp.toString()
        ..fields['signature'] = sig.signature
        ..fields['folder'] = sig.folder
        ..fields['public_id'] = sig.publicId
        ..fields['allowed_formats'] = sig.allowedFormats;
      if (sig.transformation != null && sig.transformation!.isNotEmpty) {
        request.fields['transformation'] = sig.transformation!;
      }
      if (sig.uploadPreset != null && sig.uploadPreset!.isNotEmpty) {
        request.fields['upload_preset'] = sig.uploadPreset!;
      }
      request.files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: filename,
            contentType: contentType,
          ),
        );

      final streamed = await _uploadClient.send(request).timeout(_timeout);
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ClosetApiException(
          'Không thể tải ảnh lên kho lưu trữ. Vui lòng thử lại.',
          statusCode: response.statusCode,
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const ClosetApiException(
          'Phản hồi tải ảnh không hợp lệ. Vui lòng thử lại.',
        );
      }

      final secureUrl =
          (decoded['secure_url'] as String?)?.trim() ??
          (decoded['url'] as String?)?.trim() ??
          '';
      final publicId =
          (decoded['public_id'] as String?)?.trim() ?? sig.fullPublicId;
      if (secureUrl.isEmpty || publicId.isEmpty) {
        throw const ClosetApiException(
          'Kho ảnh không trả về đường dẫn hợp lệ. Vui lòng thử lại.',
        );
      }

      return UploadedMedia(secureUrl: secureUrl, publicId: publicId);
    } on ClosetApiException {
      rethrow;
    } on TimeoutException {
      throw const ClosetApiException(
        'Tải ảnh lên quá chậm. Vui lòng kiểm tra mạng và thử lại.',
      );
    } on SocketException {
      throw const ClosetApiException(
        'Không có kết nối mạng để tải ảnh lên. Vui lòng thử lại.',
      );
    } on http.ClientException {
      throw const ClosetApiException(
        'Quá trình tải ảnh bị gián đoạn. Vui lòng thử lại.',
      );
    } on FormatException {
      throw const ClosetApiException(
        'Phản hồi tải ảnh không hợp lệ. Vui lòng thử lại.',
      );
    }
  }

  @override
  Future<bool> deleteMedia(String publicId) async {
    final trimmed = publicId.trim();
    if (trimmed.isEmpty) return false;
    final result = await _apiClient.deleteJson('/api/media', {
      'publicId': trimmed,
    });
    return result['deleted'] == true || result['status'] == 'not found';
  }
}
