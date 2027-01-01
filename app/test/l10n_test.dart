import 'dart:convert';
import 'dart:io';

import 'package:familienhub/l10n/l10n.dart';
import 'package:familienhub/models/task.dart';
import 'package:familienhub/screens/more/appearance_screen.dart';
import 'package:familienhub/screens/more/more_screen.dart';
import 'package:familienhub/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Englische Fassung (#5): Sprache nach Gerät oder Wahl, alle Texte übersetzt.
void main() {
  setUp(setUpTestEnv);
  tearDown(() => setAppLanguage('de'));

  test('German and English are both complete and use the same placeholders', () {
    Map<String, dynamic> arb(String lang) =>
        jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync()) as Map<String, dynamic>;
    Set<String> texts(Map<String, dynamic> m) => {for (final k in m.keys) if (!k.startsWith('@')) k};
    final de = arb('de'), en = arb('en');
    expect(texts(en).length, greaterThan(500));
    expect(texts(de), texts(en));
    final placeholder = RegExp(r'(?<![\w=])\{(\w+)[,}]'); // nicht die Zweige von plural ({Termin})
    for (final k in texts(en)) {
      Set<String?> used(Map<String, dynamic> m) => placeholder.allMatches(m[k] as String).map((m) => m.group(1)).toSet();
      expect(used(de), used(en), reason: 'Platzhalter in $k');
    }
  });

  test('dates in a language that has no own patterns', () {
    final day = DateTime(2026, 10, 4, 9, 5);
    String fr(String pattern) => DateFormat(datePattern(pattern, 'fr'), intlLocale('fr')).format(day);
    expect(fr('EEEE, d. MMMM'), 'dimanche, 4 octobre');
    expect(fr('EEE, d. MMMM y'), 'dim., 4 octobre 2026');
    expect(fr('d.M.'), '4/10');
    expect(fr('E, d.M.'), 'dim., 4/10');
    expect(fr('dd.MM. HH:mm'), '04/10 09:05');
    expect(fr('d.M.yyyy HH:mm'), '4/10/2026 09:05');
    expect(fr('d.'), '4');
    expect(intlLocale('xx'), 'en_US'); // unknown to intl
  });

  test('every date pattern in the code has an English counterpart', () {
    final used = {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
        for (final m in RegExp(r"localDate\('([^']+)'\)").allMatches(f.readAsStringSync())) m.group(1)!,
    };
    expect(used.length, greaterThan(10));
    for (final p in used.where((p) => p.contains('d.') || p.contains('M.'))) {
      expect(datePattern(p, 'en'), isNot(contains(RegExp(r'd\.|M\.'))), reason: p);
    }
  });

  test('Sprache: Wahl schlägt Gerät, unbekannte Gerätesprache wird Englisch', () {
    expect(resolveLanguage('en', device: const Locale('de')), 'en');
    expect(resolveLanguage('de', device: const Locale('en')), 'de');
    expect(resolveLanguage('system', device: const Locale('de', 'AT')), 'de');
    expect(resolveLanguage('system', device: const Locale('fr')), 'en');
    expect(resolveLanguage(null, device: const Locale('en', 'GB')), 'en');
  });

  test('Datum und Plural auf Englisch', () {
    setAppLanguage('en');
    final now = DateTime(2026, 10, 19, 9);
    expect(dayLabel(DateTime(2026, 10, 19), now: now), 'Today');
    expect(dayLabel(DateTime(2026, 10, 22), now: now), 'Thursday, October 22');
    expect(l10n.pendingWaiting(1), '1 change waiting for network');
    expect(l10n.pendingWaiting(3), '3 changes waiting for network');
    expect(TaskView.forMe.label, 'For me');
    setAppLanguage('de');
    expect(dayLabel(DateTime(2026, 10, 22), now: now), 'Donnerstag, 22. Oktober');
    expect(l10n.pendingWaiting(3), '3 Änderungen warten auf Netz');
  });

  testWidgets('Mehr-Seite auf Englisch', (tester) async {
    setAppLanguage('en');
    await setScreenSize(tester, const Size(420, 2400));
    final backend = FakeBackend();
    addDefaults(backend);
    await tester.pumpWidget(appWith(backend.api(), const MoreScreen()));
    await tester.pumpAndSettle();
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Reminders'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Sign out'), findsNothing);
    expect(find.text('Erinnerungen'), findsNothing);
  });

  testWidgets('Darstellung: Sprache wählen wird auf dem Gerät gespeichert', (tester) async {
    final backend = FakeBackend();
    addDefaults(backend);
    backend.json('GET', '/api/themes', {'items': []});
    await tester.pumpWidget(appWith(backend.api(), const AppearanceScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getString(languagePrefKey), 'en');
  });
}
