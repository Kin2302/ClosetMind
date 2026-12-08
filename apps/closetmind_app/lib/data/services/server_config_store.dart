import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Allows runtime backend URL overrides (and cleartext HTTP) only in debug builds
/// or when explicitly enabled at build time for local LAN testing.
const bool kAllowServerUrlOverride =
    kDebugMode || bool.fromEnvironment('ALLOW_SERVER_OVERRIDE');

/// Persists and loads an optional runtime backend base URL override (e.g. Wi-Fi LAN IP).
abstract class ServerConfigStore {
  Future<String?> loadBaseUrl();
  Future<void> saveBaseUrl(String baseUrl);
  Future<void> clearBaseUrl();
}

/// File-backed [ServerConfigStore] inside application support directory.
class FileServerConfigStore implements ServerConfigStore {
  static const _fileName = 'closetmind_server_url.txt';

  Future<File> _resolveFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  @override
  Future<String?> loadBaseUrl() async {
    try {
      final file = await _resolveFile();
      if (!await file.exists()) return null;
      final raw = (await file.readAsString()).trim();
      return ServerUrlParser.normalizeUserInput(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveBaseUrl(String baseUrl) async {
    final normalized = ServerUrlParser.normalizeUserInput(baseUrl);
    if (normalized == null) {
      throw const FormatException('Địa chỉ máy chủ không hợp lệ.');
    }
    final file = await _resolveFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(normalized, flush: true);
  }

  @override
  Future<void> clearBaseUrl() async {
    try {
      final file = await _resolveFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup errors when resetting to build-time default.
    }
  }
}

/// In-memory [ServerConfigStore] for unit/widget tests and fallback injection.
class InMemoryServerConfigStore implements ServerConfigStore {
  InMemoryServerConfigStore([String? initialBaseUrl])
    : _baseUrl = initialBaseUrl;

  String? _baseUrl;

  String? get current => _baseUrl;

  @override
  Future<String?> loadBaseUrl() async => _baseUrl;

  @override
  Future<void> saveBaseUrl(String baseUrl) async {
    final normalized = ServerUrlParser.normalizeUserInput(baseUrl);
    if (normalized == null) {
      throw const FormatException('Địa chỉ máy chủ không hợp lệ.');
    }
    _baseUrl = normalized;
  }

  @override
  Future<void> clearBaseUrl() async {
    _baseUrl = null;
  }
}

/// Normalizes user-entered LAN IP / host / URL into a clean `http(s)://host[:port]` base URL.
abstract final class ServerUrlParser {
  static const int defaultLanPort = 5080;

  static String? normalizeUserInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || RegExp(r'\s').hasMatch(trimmed)) {
      return null;
    }

    final hasScheme = trimmed.contains('://');
    var candidate = hasScheme ? trimmed : 'http://$trimmed';
    while (candidate.endsWith('/')) {
      candidate = candidate.substring(0, candidate.length - 1);
    }

    final uri = Uri.tryParse(candidate);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return null;
    }
    if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) {
      return null;
    }

    // If the user typed a bare IP/hostname like "192.168.4.16", default to Visual Studio F5 port 5080.
    if (!hasScheme && !uri.hasPort) {
      return Uri(
        scheme: scheme,
        host: uri.host,
        port: defaultLanPort,
      ).toString();
    }

    return Uri(
      scheme: scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path.isEmpty ? null : uri.path,
    ).toString();
  }

  /// Returns true for local/LAN addresses (`localhost`, `127.*`, `10.*`,
  /// `192.168.*`, `172.16-31.*`, `0.0.0.0`) or any cleartext `http://` URL.
  static bool isPrivateLanUrl(String raw) {
    final normalized = normalizeUserInput(raw);
    if (normalized == null) return false;
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty) return false;
    if (uri.scheme.toLowerCase() == 'http') return true;
    final host = uri.host.toLowerCase();
    if (host == 'localhost' || host == '0.0.0.0' || host == '::1') {
      return true;
    }
    final parts = host.split('.');
    if (parts.length == 4) {
      final a = int.tryParse(parts[0]);
      final b = int.tryParse(parts[1]);
      if (a != null && b != null) {
        if (a == 10 || a == 127) return true;
        if (a == 192 && b == 168) return true;
        if (a == 172 && b >= 16 && b <= 31) return true;
      }
    }
    return false;
  }
}
