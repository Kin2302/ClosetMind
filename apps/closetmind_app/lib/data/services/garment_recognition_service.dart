import 'dart:typed_data';

import 'package:http_parser/http_parser.dart';

import '../../domain/models/garment_recognition_result.dart';
import 'closet_api_client.dart';

abstract class GarmentRecognitionService {
  Future<GarmentRecognitionResult> recognize({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  });
}

class ApiGarmentRecognitionService implements GarmentRecognitionService {
  ApiGarmentRecognitionService({required this._apiClient});

  final ClosetApiClient _apiClient;

  @override
  Future<GarmentRecognitionResult> recognize({
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
  }) async {
    final json = await _apiClient.postMultipart(
      '/api/garment-recognition',
      fieldName: 'image',
      bytes: bytes,
      filename: filename,
      contentType: contentType,
    );
    return GarmentRecognitionResult.fromJson(json);
  }
}
