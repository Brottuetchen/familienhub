import '../l10n/l10n.dart';

/// Kinds of weather, grouped from the WMO codes the weather source sends.
enum WeatherKind {
  clear,
  partlyCloudy,
  cloudy,
  fog,
  drizzle,
  rain,
  sleet,
  snow,
  thunderstorm;

  /// WMO weather interpretation code → kind, or null for an unknown code.
  static WeatherKind? fromCode(int? code) => switch (code) {
        0 || 1 => clear,
        2 => partlyCloudy,
        3 => cloudy,
        45 || 48 => fog,
        51 || 53 || 55 => drizzle,
        61 || 63 || 65 || 80 || 81 || 82 => rain,
        56 || 57 || 66 || 67 => sleet,
        71 || 73 || 75 || 77 || 85 || 86 => snow,
        95 || 96 || 99 => thunderstorm,
        _ => null,
      };

  String get label => switch (this) {
        clear => l10n.weatherClear,
        partlyCloudy => l10n.weatherPartlyCloudy,
        cloudy => l10n.weatherCloudy,
        fog => l10n.weatherFog,
        drizzle => l10n.weatherDrizzle,
        rain => l10n.weatherRain,
        sleet => l10n.weatherSleet,
        snow => l10n.weatherSnow,
        thunderstorm => l10n.weatherThunderstorm,
      };
}

/// The current weather as `/api/today` sends it. The server's own description is German only, so the app
/// names the weather itself.
class CurrentWeather {
  final double temperature; // °C
  final WeatherKind? kind;
  const CurrentWeather({required this.temperature, this.kind});

  /// Null without a temperature: weather switched off, or the service did not answer.
  static CurrentWeather? fromJson(Object? json) {
    if (json is! Map) return null;
    final temperature = json['temperature'];
    if (temperature is! num) return null;
    final code = json['code'];
    return CurrentWeather(
      temperature: temperature.toDouble(),
      kind: WeatherKind.fromCode(code is num ? code.toInt() : null),
    );
  }

  /// "18 °C", never "-0 °C".
  String get temperatureLabel => '${temperature.round()} °C';
}
