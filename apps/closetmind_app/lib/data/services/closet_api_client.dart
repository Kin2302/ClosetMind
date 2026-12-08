import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'server_config_store.dart';

class ClosetApiException implements Exception {
  const ClosetApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class BinaryApiResponse {
  const BinaryApiResponse({
    required this.bytes,
    required this.contentType,
    required this.headers,
  });

  final Uint8List bytes;
  final String contentType;
  final Map<String, String> headers;
}

class ServerHealthResult {
  const ServerHealthResult({
    required this.ok,
    required this.elapsedMs,
    this.statusCode,
    this.errorMessage,
  });

  final bool ok;
  final int elapsedMs;
  final int? statusCode;
  final String? errorMessage;
}

/// Authenticated HTTP client for the ClosetMind .NET 10 AI Gateway.
class ClosetApiClient {
  static const String defaultProductionBaseUrl =
      'https://closetmind-jkn9.onrender.com';

  ClosetApiClient({
    String? baseUrl,
    String? initialOverrideUrl,
    http.Client? httpClient,
    required this._getIdToken,
    this._timeout = const Duration(seconds: 60),
    this.allowInsecureHttp = kAllowServerUrlOverride,
    this.allowRuntimeOverride = kAllowServerUrlOverride,
  }) : defaultBaseUrl = _normalizeBaseUrl(
         baseUrl ??
             const String.fromEnvironment(
               'API_BASE_URL',
               defaultValue: defaultProductionBaseUrl,
             ),
       ),
       _baseUrl = _normalizeBaseUrl(
         (allowRuntimeOverride &&
                 initialOverrideUrl != null &&
                 initialOverrideUrl.trim().isNotEmpty)
             ? initialOverrideUrl
             : (baseUrl ??
                   const String.fromEnvironment(
                     'API_BASE_URL',
                     defaultValue: defaultProductionBaseUrl,
                   )),
       ),
       _http = httpClient ?? http.Client();

  final String defaultBaseUrl;
  String _baseUrl;
  final http.Client _http;
  final Future<String?> Function() _getIdToken;
  final Duration _timeout;
  final bool allowInsecureHttp;
  final bool allowRuntimeOverride;
  bool _warmUpInFlight = false;

  String get baseUrl => _baseUrl;

  bool get hasCustomBaseUrl => _baseUrl != defaultBaseUrl;

  void updateBaseUrl(String nextUrl) {
    if (!allowRuntimeOverride) return;
    final normalized = _normalizeBaseUrl(nextUrl);
    if (normalized.isEmpty) return;
    _baseUrl = normalized;
  }

  void resetBaseUrl() {
    _baseUrl = defaultBaseUrl;
  }

  static bool isConnectionErrorMessage(String? message) {
    if (message == null || message.trim().isEmpty) return false;
    final lower = message.toLowerCase();
    return lower.contains('kết nối') ||
        lower.contains('phản hồi quá chậm') ||
        lower.contains('máy chủ');
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  Future<bool> checkHealth() async {
    final result = await checkHealthAt(_baseUrl);
    return result.ok;
  }

  /// Sends a non-blocking `/health` ping so Render Free Tier wakes up early.
  Future<void> warmUp({Duration timeout = const Duration(seconds: 55)}) async {
    if (_warmUpInFlight) return;
    _warmUpInFlight = true;
    try {
      await _http.get(Uri.parse('$_baseUrl/health')).timeout(timeout);
    } catch (_) {
      // Best-effort background warmup; never surface startup errors.
    } finally {
      _warmUpInFlight = false;
    }
  }

  Future<ServerHealthResult> checkHealthAt(
    String targetBaseUrl, {
    Duration timeout = const Duration(seconds: 55),
  }) async {
    final normalized = _normalizeBaseUrl(targetBaseUrl);
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _http
          .get(Uri.parse('$normalized/health'))
          .timeout(timeout);
      stopwatch.stop();
      if (response.statusCode == 200) {
        return ServerHealthResult(
          ok: true,
          elapsedMs: stopwatch.elapsedMilliseconds,
          statusCode: 200,
        );
      }
      return ServerHealthResult(
        ok: false,
        elapsedMs: stopwatch.elapsedMilliseconds,
        statusCode: response.statusCode,
        errorMessage: 'Máy chủ trả về mã ${response.statusCode}.',
      );
    } on TimeoutException {
      stopwatch.stop();
      return ServerHealthResult(
        ok: false,
        elapsedMs: stopwatch.elapsedMilliseconds,
        errorMessage:
            'Máy chủ phản hồi chậm (có thể đang khởi động lại sau khi nghỉ). Vui lòng đợi thêm vài giây rồi thử lại.',
      );
    } on SocketException {
      stopwatch.stop();
      return ServerHealthResult(
        ok: false,
        elapsedMs: stopwatch.elapsedMilliseconds,
        errorMessage:
            'Không thể kết nối tới $normalized. Hãy kiểm tra mạng và địa chỉ máy chủ.',
      );
    } catch (_) {
      stopwatch.stop();
      return ServerHealthResult(
        ok: false,
        elapsedMs: stopwatch.elapsedMilliseconds,
        errorMessage: 'Không thể kết nối tới máy chủ.',
      );
    }
  }

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) async {
    final token = await _requireToken();
    final uri = _buildUri(path);

    return _send(() async {
      return _http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json; charset=utf-8',
              'Accept': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout ?? _timeout);
    });
  }

  Future<Map<String, dynamic>> deleteJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    final token = await _requireToken();
    final uri = _buildUri(path);

    return _send(() async {
      final request = http.Request('DELETE', uri)
        ..headers['Authorization'] = 'Bearer $token'
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..headers['Accept'] = 'application/json'
        ..body = jsonEncode(body);
      final streamed = await _http.send(request).timeout(_timeout);
      return http.Response.fromStream(streamed);
    });
  }

  Future<Map<String, dynamic>> postMultipart(
    String path, {
    required String fieldName,
    required Uint8List bytes,
    required String filename,
    required MediaType contentType,
    Duration timeout = const Duration(seconds: 65),
  }) async {
    final token = await _requireToken();
    final uri = _buildUri(path);

    return _send(() async {
      final request = http.MultipartRequest('POST', uri)
        ..headers['Authorization'] = 'Bearer $token'
        ..headers['Accept'] = 'application/json'
        ..files.add(
          http.MultipartFile.fromBytes(
            fieldName,
            bytes,
            filename: filename,
            contentType: contentType,
          ),
        );
      final streamed = await _http.send(request).timeout(timeout);
      return http.Response.fromStream(streamed);
    });
  }

  Future<BinaryApiResponse> postMultipartBinary(
    String path, {
    required List<http.MultipartFile> files,
    required Map<String, String> fields,
    Duration timeout = const Duration(seconds: 185),
  }) async {
    final token = await _requireToken();
    final uri = _buildUri(path);

    try {
      final request = http.MultipartRequest('POST', uri)
        ..headers['Authorization'] = 'Bearer $token'
        ..fields.addAll(fields)
        ..files.addAll(files);
      final streamed = await _http.send(request).timeout(timeout);
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (response.bodyBytes.isEmpty) {
          throw ClosetApiException(
            'Máy chủ thử đồ không trả về dữ liệu ảnh.',
            statusCode: response.statusCode,
          );
        }
        final normalizedHeaders = <String, String>{
          for (final entry in response.headers.entries)
            entry.key.toLowerCase(): entry.value,
        };
        return BinaryApiResponse(
          bytes: response.bodyBytes,
          contentType: normalizedHeaders['content-type'] ?? 'image/png',
          headers: normalizedHeaders,
        );
      }

      _parseJsonResponse(response);
      throw ClosetApiException(
        'Không thể hoàn tất yêu cầu. Vui lòng thử lại.',
        statusCode: response.statusCode,
      );
    } on TimeoutException {
      throw const ClosetApiException(
        'Máy chủ AI đang khởi động lại hoặc phản hồi chậm (mất khoảng 30–50 giây ở lượt đầu). Vui lòng bấm thử lại sau vài giây.',
      );
    } on SocketException {
      throw const ClosetApiException(
        'Không thể kết nối tới máy chủ. Hãy kiểm tra mạng và thử lại.',
      );
    } on http.ClientException {
      throw const ClosetApiException(
        'Kết nối tới máy chủ bị gián đoạn. Vui lòng thử lại.',
      );
    }
  }

  Future<String> _requireToken() async {
    final token = await _getIdToken();
    if (token == null || token.isEmpty) {
      throw const ClosetApiException(
        'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        statusCode: 401,
      );
    }
    return token;
  }

  Uri _buildUri(String path) {
    if (!allowInsecureHttp && !_baseUrl.toLowerCase().startsWith('https://')) {
      throw const ClosetApiException(
        'Bản phát hành yêu cầu địa chỉ máy chủ HTTPS hợp lệ.',
      );
    }
    return Uri.parse('$baseUrl${path.startsWith('/') ? path : '/$path'}');
  }

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() execute,
  ) async {
    try {
      final response = await execute();
      return _parseJsonResponse(response);
    } on TimeoutException {
      throw const ClosetApiException(
        'Máy chủ AI đang khởi động lại hoặc phản hồi chậm (mất khoảng 30–50 giây ở lượt đầu). Vui lòng bấm thử lại sau vài giây.',
      );
    } on SocketException {
      throw const ClosetApiException(
        'Không thể kết nối tới máy chủ. Hãy kiểm tra mạng và thử lại.',
      );
    } on http.ClientException {
      throw const ClosetApiException(
        'Kết nối tới máy chủ bị gián đoạn. Vui lòng thử lại.',
      );
    }
  }

  Map<String, dynamic> _parseJsonResponse(http.Response response) {
    Map<String, dynamic>? payload;
    if (response.bodyBytes.isNotEmpty) {
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          payload = decoded;
        }
      } catch (_) {
        payload = null;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (payload != null) return payload;
      throw ClosetApiException(
        'Dữ liệu máy chủ trả về không đúng định dạng.',
        statusCode: response.statusCode,
      );
    }

    final detail = (payload?['detail'] as String?)?.trim();
    final title = (payload?['title'] as String?)?.trim();
    final serverMessage = _resolveServerMessage(detail, title);

    if (response.statusCode == 401) {
      throw const ClosetApiException(
        'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        statusCode: 401,
      );
    }
    if (response.statusCode == 429) {
      throw ClosetApiException(
        serverMessage ??
            'Bạn đang gửi yêu cầu quá nhanh. Vui lòng đợi một chút rồi thử lại.',
        statusCode: 429,
      );
    }
    if (response.statusCode >= 500) {
      final fallback =
          (response.statusCode == 502 ||
              response.statusCode == 503 ||
              response.statusCode == 504)
          ? 'Máy chủ AI đang khởi động lại. Vui lòng đợi 20–30 giây rồi thử lại.'
          : 'Dịch vụ AI đang tạm bận. Vui lòng thử lại sau.';
      throw ClosetApiException(
        serverMessage ?? fallback,
        statusCode: response.statusCode,
      );
    }

    throw ClosetApiException(
      serverMessage ?? 'Không thể hoàn tất yêu cầu. Vui lòng thử lại.',
      statusCode: response.statusCode,
    );
  }

  static const Set<String> _genericHttpTitles = {
    'bad request',
    'unauthorized',
    'forbidden',
    'not found',
    'too many requests',
    'internal server error',
    'bad gateway',
    'service unavailable',
    'gateway timeout',
  };

  static String? _resolveServerMessage(String? detail, String? title) {
    if (detail != null && detail.isNotEmpty) return detail;
    if (title != null &&
        title.isNotEmpty &&
        !_genericHttpTitles.contains(title.toLowerCase())) {
      return title;
    }
    return null;
  }
}
