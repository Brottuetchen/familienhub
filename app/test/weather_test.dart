import 'package:familienhub/l10n/l10n.dart';
import 'package:familienhub/models/today.dart';
import 'package:familienhub/models/weather.dart';
import 'package:familienhub/providers/providers.dart';
import 'package:familienhub/screens/today/today_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  setUp(setUpTestEnv);
  tearDown(() => setAppLanguage('de'));

  // The shape the server sends (weather_connector.get_current)
  Map<String, dynamic> today(Object? weather) => {
        'date': '2026-10-19',
        'events': [],
        'tasks': {'status': 'ok', 'error': null, 'items': []},
        'meals': [],
        'shopping_open': 0,
        'reminders': [],
        'weather': weather,
      };
  const rain = {
    'location': 'Musterstadt', 'temperature': 7.6, 'apparent_temperature': 5.1, 'humidity': 81, 'wind_speed': 12.0,
    'code': 61, 'description': 'Leichter Regen', 'icon': '🌦️',
  };

  Future<void> show(WidgetTester tester, Object? weather) async {
    await setScreenSize(tester, const Size(420, 1600));
    final b = FakeBackend();
    addDefaults(b);
    b.json('GET', '/api/today', today(weather));
    await tester.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(b.api())],
      child: const MaterialApp(locale: Locale('de', 'DE'), home: TodayScreen()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('Today shows temperature and weather', (tester) async {
    await show(tester, rain);
    expect(find.text('8 °C · Regen'), findsOneWidget);
  });

  testWidgets('without an answer from the weather service there is no line', (tester) async {
    await show(tester, null);
    expect(find.byKey(const Key('today-weather')), findsNothing);
  });

  test('the app names the weather in its own language', () {
    setAppLanguage('en');
    expect(TodayData.fromJson(today(rain)).weather!.kind!.label, 'Rain');
  });

  test('incomplete answers do no harm', () {
    expect(CurrentWeather.fromJson(const {}), isNull);
    expect(CurrentWeather.fromJson(const {'temperature': null, 'code': 3}), isNull);
    final unknown = CurrentWeather.fromJson(const {'temperature': -0.4, 'code': 12345})!;
    expect(unknown.kind, isNull);
    expect(unknown.temperatureLabel, '0 °C');
  });

  test('every code the server knows has a kind', () {
    for (final code in [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 99]) {
      expect(WeatherKind.fromCode(code), isNotNull, reason: '$code');
    }
  });
}
