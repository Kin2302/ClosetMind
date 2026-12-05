import 'package:flutter/foundation.dart';

@immutable
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.temperatureC,
    required this.weatherCode,
    required this.conditionLabel,
  });

  final double temperatureC;
  final int weatherCode;
  final String conditionLabel;

  String get pillText => '${temperatureC.round()}°C · $conditionLabel';
}
