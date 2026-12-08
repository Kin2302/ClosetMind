import 'dart:convert';
import 'dart:typed_data';

import 'package:closetmind_app/data/services/closet_api_client.dart';
import 'package:closetmind_app/data/services/server_config_store.dart';
import 'package:closetmind_app/data/services/try_on_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:http_parser/http_parser.dart';

void main() {
  group('ClosetApiClient', () {
    test('defaults baseUrl to Render live production URL', () {
      final client = ClosetApiClient(
        httpClient: MockClient((_) async => http.Response('{"status":"ok"}', 200)),
        getIdToken: () async => 'jwt',
      );
      expect(client.baseUrl, 'https://closetmind-jkn9.onrender.com');
      expect(client.defaultBaseUrl, 'https://closetmind-jkn9.onrender.com');
    });

    test('attaches Bearer token and decodes JSON on 200 OK', () async {
      String? capturedAuth;
      String? capturedPath;

      final mockHttp = MockClient((request) async {
        capturedAuth = request.headers['Authorization'];
        capturedPath = request.url.path;
        return http.Response(
          jsonEncode({'status': 'ok', 'outfits': []}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test/',
        httpClient: mockHttp,
        getIdToken: () async => 'jwt-token-123',
      );

      final result = await client.postJson('/api/outfit-suggestions', {
        'occasion': 'work',
      });

      expect(capturedAuth, 'Bearer jwt-token-123');
      expect(capturedPath, '/api/outfit-suggestions');
      expect(result['status'], 'ok');
    });

    test('throws 401 ClosetApiException when Firebase token is missing', () async {
      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        getIdToken: () async => null,
      );

      await expectLater(
        () => client.postJson('/api/outfit-suggestions', {}),
        throwsA(
          isA<ClosetApiException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('extracts ProblemDetails detail on 429 rate limit', () async {
      final mockHttp = MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'title': 'Too Many Requests',
              'detail': 'Quá giới hạn yêu cầu trong phút.',
            }),
          ),
          429,
          headers: {'content-type': 'application/problem+json; charset=utf-8'},
        );
      });

      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: mockHttp,
        getIdToken: () async => 'jwt-token-123',
      );

      await expectLater(
        () => client.postJson('/api/weekly-outfits', {}),
        throwsA(
          isA<ClosetApiException>()
              .having((e) => e.statusCode, 'statusCode', 429)
              .having(
                (e) => e.message,
                'message',
                'Quá giới hạn yêu cầu trong phút.',
              ),
        ),
      );
    });

    test('extracts ProblemDetails title on 503 when detail is absent', () async {
      final mockHttp = MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'status': 503,
              'title': 'Chưa cấu hình Cloudinary trên API.',
            }),
          ),
          503,
          headers: {'content-type': 'application/problem+json; charset=utf-8'},
        );
      });

      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: mockHttp,
        getIdToken: () async => 'jwt-token-123',
      );

      await expectLater(
        () => client.postJson('/api/media/upload-signature', {}),
        throwsA(
          isA<ClosetApiException>()
              .having((e) => e.statusCode, 'statusCode', 503)
              .having(
                (e) => e.message,
                'message',
                'Chưa cấu hình Cloudinary trên API.',
              ),
        ),
      );
    });

    test('falls back to localized message when 500 title is generic English', () async {
      final mockHttp = MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({'status': 500, 'title': 'Internal Server Error'})),
          500,
          headers: {'content-type': 'application/problem+json; charset=utf-8'},
        );
      });

      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: mockHttp,
        getIdToken: () async => 'jwt-token-123',
      );

      await expectLater(
        () => client.postJson('/api/outfit-suggestions', {}),
        throwsA(
          isA<ClosetApiException>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having(
                (e) => e.message,
                'message',
                'Dịch vụ AI đang tạm bận. Vui lòng thử lại sau.',
              ),
        ),
      );
    });

    test('checkHealth returns true on 200 and false on non-200', () async {
      final okClient = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: MockClient((_) async => http.Response('{"status":"ok"}', 200)),
        getIdToken: () async => null,
      );
      final failClient = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: MockClient((_) async => http.Response('down', 503)),
        getIdToken: () async => null,
      );

      expect(await okClient.checkHealth(), isTrue);
      expect(await failClient.checkHealth(), isFalse);
    });

    test('postMultipart sends Bearer token and file bytes', () async {
      String? capturedAuth;
      String? capturedMethod;
      String? capturedContentType;
      String? capturedBody;

      final mockHttp = MockClient((request) async {
        capturedAuth = request.headers['Authorization'];
        capturedMethod = request.method;
        capturedContentType = request.headers['content-type'];
        capturedBody = request.body;
        return http.Response(
          jsonEncode({'imageStatus': 'single', 'name': 'Áo thun đen'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: mockHttp,
        getIdToken: () async => 'jwt-token-456',
      );

      final result = await client.postMultipart(
        '/api/garment-recognition',
        fieldName: 'image',
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        filename: 'cutout.png',
        contentType: MediaType('image', 'png'),
      );

      expect(capturedAuth, 'Bearer jwt-token-456');
      expect(capturedMethod, 'POST');
      expect(capturedContentType, contains('multipart/form-data'));
      expect(capturedBody, contains('name="image"'));
      expect(capturedBody, contains('filename="cutout.png"'));
      expect(result['imageStatus'], 'single');
    });

    test('deleteJson sends DELETE with JSON payload and Bearer token', () async {
      String? capturedMethod;
      String? capturedAuth;
      Map<String, dynamic>? capturedJson;

      final mockHttp = MockClient((request) async {
        capturedMethod = request.method;
        capturedAuth = request.headers['Authorization'];
        capturedJson = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'deleted': true, 'status': 'ok'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: mockHttp,
        getIdToken: () async => 'jwt-token-789',
      );

      final result = await client.deleteJson('/api/media', {
        'publicId': 'closetmind/u1/garments/abc',
      });

      expect(capturedMethod, 'DELETE');
      expect(capturedAuth, 'Bearer jwt-token-789');
      expect(capturedJson?['publicId'], 'closetmind/u1/garments/abc');
      expect(result['deleted'], isTrue);
    });

    test('postMultipartBinary returns image bytes, headers and extracts ProblemDetails on error', () async {
      String? capturedAuth;
      String? capturedBody;

      final mockHttp = MockClient((request) async {
        capturedAuth = request.headers['Authorization'];
        capturedBody = request.body;
        if (request.url.path == '/api/try-on-fail') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({'detail': 'Hàng đợi thử đồ đang đầy.'})),
            429,
            headers: {'content-type': 'application/problem+json'},
          );
        }
        return http.Response.bytes(
          [137, 80, 78, 71, 13, 10, 26, 10],
          200,
          headers: {
            'content-type': 'image/png',
            'x-tryon-cache': 'HIT',
          },
        );
      });

      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: mockHttp,
        getIdToken: () async => 'jwt-tryon',
      );

      final res = await client.postMultipartBinary(
        '/api/try-on',
        fields: {'Category': 'tops', 'GarmentPhotoType': 'flat-lay'},
        files: [
          http.MultipartFile.fromBytes(
            'PersonImage',
            [1, 2, 3],
            filename: 'person.jpg',
            contentType: MediaType('image', 'jpeg'),
          ),
        ],
      );

      expect(capturedAuth, 'Bearer jwt-tryon');
      expect(capturedBody, contains('name="Category"'));
      expect(capturedBody, contains('tops'));
      expect(res.contentType, 'image/png');
      expect(res.headers['x-tryon-cache'], 'HIT');
      expect(res.bytes, hasLength(8));

      await expectLater(
        () => client.postMultipartBinary(
          '/api/try-on-fail',
          fields: const {'Category': 'tops'},
          files: const [],
        ),
        throwsA(
          isA<ClosetApiException>()
              .having((e) => e.statusCode, 'statusCode', 429)
              .having((e) => e.message, 'message', 'Hàng đợi thử đồ đang đầy.'),
        ),
      );
    });

    test('supports dynamic baseUrl update, reset, and checkHealthAt', () async {
      final requestedHosts = <String>[];
      final mockHttp = MockClient((request) async {
        requestedHosts.add(request.url.host);
        return http.Response('{"status":"ok"}', 200);
      });

      final client = ClosetApiClient(
        baseUrl: 'http://10.0.2.2:5080',
        initialOverrideUrl: 'http://192.168.4.16:5080/',
        httpClient: mockHttp,
        getIdToken: () async => 'jwt',
      );

      expect(client.baseUrl, 'http://192.168.4.16:5080');
      expect(client.hasCustomBaseUrl, isTrue);

      final health = await client.checkHealthAt('http://192.168.1.99:5080');
      expect(health.ok, isTrue);
      expect(health.statusCode, 200);

      client.updateBaseUrl('http://192.168.1.99:5080/');
      expect(client.baseUrl, 'http://192.168.1.99:5080');
      await client.checkHealth();
      expect(requestedHosts.last, '192.168.1.99');

      client.resetBaseUrl();
      expect(client.baseUrl, 'http://10.0.2.2:5080');
      expect(client.hasCustomBaseUrl, isFalse);
    });

    test('isConnectionErrorMessage detects network & timeout messages', () {
      expect(
        ClosetApiClient.isConnectionErrorMessage(
          'Không thể kết nối tới máy chủ. Hãy kiểm tra mạng và thử lại.',
        ),
        isTrue,
      );
      expect(
        ClosetApiClient.isConnectionErrorMessage(
          'Máy chủ AI phản hồi quá chậm. Vui lòng thử lại sau ít phút.',
        ),
        isTrue,
      );
      expect(
        ClosetApiClient.isConnectionErrorMessage('Dữ liệu không hợp lệ.'),
        isFalse,
      );
    });

    test('warmUp sends GET /health, deduplicates concurrent calls, and swallows errors', () async {
      var calls = 0;
      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: MockClient((request) async {
          calls++;
          expect(request.url.path, '/health');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response('down', 503);
        }),
        getIdToken: () async => null,
      );

      await Future.wait([client.warmUp(), client.warmUp()]);
      expect(calls, 1);

      final throwingClient = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: MockClient((_) async => throw Exception('offline')),
        getIdToken: () async => null,
      );
      await throwingClient.warmUp();
    });

    test('returns waking-up message on 503 without custom title/detail', () async {
      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.test',
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({'status': 503, 'title': 'Service Unavailable'}),
            503,
            headers: {'content-type': 'application/problem+json'},
          ),
        ),
        getIdToken: () async => 'jwt-token',
      );

      await expectLater(
        () => client.postJson('/api/outfit-suggestions', {}),
        throwsA(
          isA<ClosetApiException>()
              .having((e) => e.statusCode, 'statusCode', 503)
              .having(
                (e) => e.message,
                'message',
                contains('khởi động lại'),
              ),
        ),
      );
    });
  });

  group('ServerUrlParser', () {
    test('normalizes bare IP, IP:port, https URLs and rejects invalid inputs', () {
      expect(
        ServerUrlParser.normalizeUserInput('192.168.4.16'),
        'http://192.168.4.16:5080',
      );
      expect(
        ServerUrlParser.normalizeUserInput('192.168.4.16:5000/'),
        'http://192.168.4.16:5000',
      );
      expect(
        ServerUrlParser.normalizeUserInput('https://api.closetmind.app///'),
        'https://api.closetmind.app',
      );
      expect(ServerUrlParser.normalizeUserInput(''), isNull);
      expect(ServerUrlParser.normalizeUserInput('ftp://192.168.1.1'), isNull);
      expect(ServerUrlParser.normalizeUserInput('192.168.1.1 5080'), isNull);
    });

    test('isPrivateLanUrl detects LAN/http URLs and allows HTTPS Render URL', () {
      expect(ServerUrlParser.isPrivateLanUrl('http://192.168.4.16:5080'), isTrue);
      expect(ServerUrlParser.isPrivateLanUrl('http://10.0.2.2:5080'), isTrue);
      expect(ServerUrlParser.isPrivateLanUrl('http://localhost:5080'), isTrue);
      expect(ServerUrlParser.isPrivateLanUrl('http://example.com'), isTrue);
      expect(
        ServerUrlParser.isPrivateLanUrl('https://closetmind-jkn9.onrender.com'),
        isFalse,
      );
    });
  });

  group('ClosetApiClient release security guards', () {
    test('blocks cleartext http requests when allowInsecureHttp is false', () async {
      var httpCalled = false;
      final client = ClosetApiClient(
        baseUrl: 'http://10.0.2.2:5000',
        allowInsecureHttp: false,
        allowRuntimeOverride: false,
        httpClient: MockClient((_) async {
          httpCalled = true;
          return http.Response('{}', 200);
        }),
        getIdToken: () async => 'jwt-token',
      );

      await expectLater(
        () => client.postJson('/api/outfit-suggestions', {'occasion': 'work'}),
        throwsA(isA<ClosetApiException>()),
      );
      expect(httpCalled, isFalse);
    });

    test('ignores initialOverrideUrl and updateBaseUrl when allowRuntimeOverride is false', () {
      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.app',
        initialOverrideUrl: 'https://evil.example.com',
        allowInsecureHttp: false,
        allowRuntimeOverride: false,
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        getIdToken: () async => 'jwt-token',
      );

      expect(client.baseUrl, 'https://api.closetmind.app');
      client.updateBaseUrl('https://attacker.example.com');
      expect(client.baseUrl, 'https://api.closetmind.app');
    });
  });

  group('ApiTryOnService consent field', () {
    test('sends ConsentConfirmed=true on both tryOn and tryOnOutfit', () async {
      final capturedBodies = <String>[];
      final client = ClosetApiClient(
        baseUrl: 'https://api.closetmind.app',
        allowInsecureHttp: false,
        allowRuntimeOverride: false,
        httpClient: MockClient((request) async {
          capturedBodies.add(request.body);
          return http.Response.bytes(
            [137, 80, 78, 71, 13, 10, 26, 10],
            200,
            headers: {
              'content-type': 'image/png',
              'x-tryon-cache': 'MISS',
            },
          );
        }),
        getIdToken: () async => 'jwt-token',
      );
      final service = ApiTryOnService(apiClient: client);
      final sampleImg = LoadedImageBytes(
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        filename: 'img.png',
        contentType: MediaType('image', 'png'),
      );

      await service.tryOn(
        personImage: sampleImg,
        garmentImage: sampleImg,
        category: 'tops',
      );
      await service.tryOnOutfit(
        personImage: sampleImg,
        items: [
          OutfitTryOnItem(
            category: 'tops',
            garmentPhotoType: 'flat-lay',
            image: sampleImg,
          ),
        ],
      );

      expect(capturedBodies, hasLength(2));
      for (final body in capturedBodies) {
        expect(body, contains('name="ConsentConfirmed"'));
        expect(body, contains('true'));
      }
    });
  });
}
