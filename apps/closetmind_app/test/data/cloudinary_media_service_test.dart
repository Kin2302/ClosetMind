import 'dart:convert';
import 'dart:typed_data';

import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/services/cloudinary_media_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:http_parser/http_parser.dart';

void main() {
  group('CloudinaryMediaService', () {
    test('requests signature then uploads multipart directly to Cloudinary', () async {
      String? signaturePurpose;
      String? uploadUrl;
      String? uploadBody;

      final apiHttp = MockClient((request) async {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        signaturePurpose = payload['purpose'] as String?;
        return http.Response(
          jsonEncode({
            'cloudName': 'demo-cloud',
            'apiKey': 'api-key-1',
            'timestamp': 1763900000,
            'signature': 'signed-sha1-hex',
            'folder': 'closetmind/u1/garments',
            'publicId': 'img123',
            'fullPublicId': 'closetmind/u1/garments/img123',
            'allowedFormats': 'jpg,jpeg,png,webp',
            'uploadUrl': 'https://api.cloudinary.com/v1_1/demo-cloud/image/upload',
            'maxUploadBytes': 6291456,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final uploadHttp = MockClient((request) async {
        uploadUrl = request.url.toString();
        uploadBody = request.body;
        return http.Response(
          jsonEncode({
            'secure_url':
                'https://res.cloudinary.com/demo-cloud/image/upload/v1/closetmind/u1/garments/img123.png',
            'public_id': 'closetmind/u1/garments/img123',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = CloudinaryMediaService(
        apiClient: ClosetApiClient(
          baseUrl: 'https://api.closetmind.test',
          httpClient: apiHttp,
          getIdToken: () async => 'jwt-token',
        ),
        uploadClient: uploadHttp,
      );

      final uploaded = await service.uploadGarmentImage(
        bytes: Uint8List.fromList([10, 20, 30, 40]),
        filename: 'garment_cutout.png',
        contentType: MediaType('image', 'png'),
      );

      expect(signaturePurpose, 'garments');
      expect(
        uploadUrl,
        'https://api.cloudinary.com/v1_1/demo-cloud/image/upload',
      );
      expect(uploadBody, contains('signed-sha1-hex'));
      expect(uploadBody, contains('closetmind/u1/garments'));
      expect(uploadBody, contains('name="file"'));
      expect(uploaded.publicId, 'closetmind/u1/garments/img123');
      expect(uploaded.secureUrl, startsWith('https://res.cloudinary.com/'));
    });

    test('rejects images exceeding maxUploadBytes before calling Cloudinary', () async {
      var uploadCalled = false;
      final apiHttp = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'cloudName': 'demo-cloud',
            'apiKey': 'api-key-1',
            'timestamp': 1763900000,
            'signature': 'signed-sha1-hex',
            'folder': 'closetmind/u1/garments',
            'publicId': 'img123',
            'fullPublicId': 'closetmind/u1/garments/img123',
            'allowedFormats': 'jpg,jpeg,png,webp',
            'uploadUrl': 'https://api.cloudinary.com/v1_1/demo-cloud/image/upload',
            'maxUploadBytes': 8,
          }),
          200,
        );
      });
      final uploadHttp = MockClient((_) async {
        uploadCalled = true;
        return http.Response('{}', 200);
      });

      final service = CloudinaryMediaService(
        apiClient: ClosetApiClient(
          baseUrl: 'https://api.closetmind.test',
          httpClient: apiHttp,
          getIdToken: () async => 'jwt-token',
        ),
        uploadClient: uploadHttp,
      );

      await expectLater(
        () => service.uploadGarmentImage(
          bytes: Uint8List(16),
          filename: 'big.png',
          contentType: MediaType('image', 'png'),
        ),
        throwsA(isA<ClosetApiException>()),
      );
      expect(uploadCalled, isFalse);
    });

    test('deleteMedia returns true for both ok and not found responses', () async {
      final responses = [
        {'deleted': true, 'status': 'ok'},
        {'deleted': false, 'status': 'not found'},
      ];
      var index = 0;

      final apiHttp = MockClient((request) async {
        expect(request.method, 'DELETE');
        return http.Response(jsonEncode(responses[index++]), 200);
      });

      final service = CloudinaryMediaService(
        apiClient: ClosetApiClient(
          baseUrl: 'https://api.closetmind.test',
          httpClient: apiHttp,
          getIdToken: () async => 'jwt-token',
        ),
      );

      expect(await service.deleteMedia('closetmind/u1/garments/a'), isTrue);
      expect(await service.deleteMedia('closetmind/u1/garments/b'), isTrue);
    });

    test('uploadTryOnResult requests signature with purpose tryon-results', () async {
      String? signaturePurpose;
      final apiHttp = MockClient((request) async {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        signaturePurpose = payload['purpose'] as String?;
        return http.Response(
          jsonEncode({
            'cloudName': 'demo-cloud',
            'apiKey': 'api-key-1',
            'timestamp': 1763900000,
            'signature': 'signed-sha1-hex',
            'folder': 'closetmind/u1/tryon-results',
            'publicId': 'tryon123',
            'fullPublicId': 'closetmind/u1/tryon-results/tryon123',
            'allowedFormats': 'jpg,jpeg,png,webp',
            'uploadUrl': 'https://api.cloudinary.com/v1_1/demo-cloud/image/upload',
            'maxUploadBytes': 6291456,
          }),
          200,
        );
      });
      final uploadHttp = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'secure_url':
                'https://res.cloudinary.com/demo-cloud/image/upload/v1/closetmind/u1/tryon-results/tryon123.png',
            'public_id': 'closetmind/u1/tryon-results/tryon123',
          }),
          200,
        );
      });

      final service = CloudinaryMediaService(
        apiClient: ClosetApiClient(
          baseUrl: 'https://api.closetmind.test',
          httpClient: apiHttp,
          getIdToken: () async => 'jwt-token',
        ),
        uploadClient: uploadHttp,
      );

      final uploaded = await service.uploadTryOnResult(
        bytes: Uint8List.fromList([10, 20, 30, 40]),
        filename: 'tryon.png',
        contentType: MediaType('image', 'png'),
      );

      expect(signaturePurpose, 'tryon-results');
      expect(uploaded.publicId, 'closetmind/u1/tryon-results/tryon123');
    });

    test('forwards signed transformation and upload_preset fields to Cloudinary', () async {
      String? uploadBody;
      final apiHttp = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'cloudName': 'demo-cloud',
            'apiKey': 'api-key-1',
            'timestamp': 1763900000,
            'signature': 'signed-sha1-hex',
            'folder': 'closetmind/u1/garments',
            'publicId': 'img456',
            'fullPublicId': 'closetmind/u1/garments/img456',
            'allowedFormats': 'jpg,jpeg,png,webp',
            'uploadUrl': 'https://api.cloudinary.com/v1_1/demo-cloud/image/upload',
            'maxUploadBytes': 5242880,
            'transformation': 'c_limit,w_1600,h_1600,q_auto:good',
            'uploadPreset': 'closetmind_signed',
          }),
          200,
        );
      });
      final uploadHttp = MockClient((request) async {
        uploadBody = request.body;
        return http.Response(
          jsonEncode({
            'secure_url': 'https://res.cloudinary.com/demo-cloud/image/upload/v1/closetmind/u1/garments/img456.png',
            'public_id': 'closetmind/u1/garments/img456',
          }),
          200,
        );
      });

      final service = CloudinaryMediaService(
        apiClient: ClosetApiClient(
          baseUrl: 'https://api.closetmind.test',
          httpClient: apiHttp,
          getIdToken: () async => 'jwt-token',
        ),
        uploadClient: uploadHttp,
      );

      await service.uploadGarmentImage(
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        filename: 'cutout.png',
        contentType: MediaType('image', 'png'),
      );

      expect(uploadBody, contains('name="transformation"'));
      expect(uploadBody, contains('c_limit,w_1600,h_1600,q_auto:good'));
      expect(uploadBody, contains('name="upload_preset"'));
      expect(uploadBody, contains('closetmind_signed'));
    });
  });
}
