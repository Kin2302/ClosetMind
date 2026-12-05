import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/weather_snapshot.dart';

/// Lightweight free Open-Meteo client for the Closet header weather pill.
/// Fails silently to `null` so offline or slow networks never block the wardrobe.
class OpenMeteoClient {
  OpenMeteoClient({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Defaults to Ho Chi Minh City when location permission is not requested yet.
  Future<WeatherSnapshot?> fetchCurrent({
    double latitude = 10.7769,
    double longitude = 106.7009,
  }) async {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': latitude.toStringAsFixed(2),
      'longitude': longitude.toStringAsFixed(2),
      'current': 'temperature_2m,weather_code',
      'timezone': 'auto',
    });

    try {
      final response = await _http.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final current = decoded['current'];
      if (current is! Map<String, dynamic>) return null;

      final temp = (current['temperature_2m'] as num?)?.toDouble();
      final code = (current['weather_code'] as num?)?.toInt();
      if (temp == null || code == null) return null;

      return WeatherSnapshot(
        temperatureC: temp,
        weatherCode: code,
        conditionLabel: _mapWmoToVietnamese(code),
      );
    } catch (_) {
      return null;
    }
  }

  static String _mapWmoToVietnamese(int code) {
    return switch (code) {
      0 => 'Trời quang',
      1 || 2 => 'Ít mây',
      3 => 'Nhiều mây',
      45 || 48 => 'Sương mù',
      51 || 53 || 55 => 'Mưa phùn',
      61 || 63 || 80 || 81 => 'Mưa nhẹ',
      65 || 82 => 'Mưa lớn',
      95 || 96 || 99 => 'Có dông',
      _ => 'Thời tiết ổn định',
    };
  }
}
