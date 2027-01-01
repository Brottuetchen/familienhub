import 'dart:convert';

import 'package:familienhub/demo/demo_backend.dart';
import 'package:familienhub/l10n/l10n.dart';
import 'package:familienhub/main.dart';
import 'package:familienhub/main_demo.dart';
import 'package:familienhub/models/calendar_event.dart';
import 'package:familienhub/models/task.dart';
import 'package:familienhub/models/today_layout.dart';
import 'package:familienhub/providers/kiosk_provider.dart';
import 'package:familienhub/providers/providers.dart';
import 'package:familienhub/screens/kiosk/kiosk_screen.dart';
import 'package:familienhub/screens/main_shell.dart';
import 'package:familienhub/services/screen_control.dart';
import 'package:familienhub/widgets/hub_nav_bar.dart';
import 'package:familienhub/widgets/masonry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

class _FakeScreen extends ScreenControl {
  bool on = false;
  bool full = false;

  @override
  bool get canKeepOn => true;
  @override
  Future<void> keepOn(bool value) async => on = value;
  @override
  void fullscreen(bool value) => full = value;
}

/// A wall tablet with the server's answers for an account with [role].
FakeBackend _wall({String role = 'guest', Object? layout, List<Object> pluginCards = const []}) {
  final b = FakeBackend();
  addDefaults(b);
  b.json('GET', '/api/auth/me', {'id': 9, 'username': 'wand', 'full_name': 'Wand', 'role': role});
  b.json('GET', '/api/modules', {
    'modules': {for (final m in ['today', 'meals', 'tasks', 'calendar', 'shopping']) m: {'enabled': true}},
    'plugins': [],
  });
  b.json('GET', '/api/today', {
    'date': '2026-10-19',
    'events': [],
    'tasks': {'status': 'ok', 'error': null, 'items': []},
    'meals': [],
    'shopping_open': 1,
    'reminders': [],
    'weather': {'temperature': 12.2, 'code': 3},
    'plugin_cards': pluginCards,
  });
  b.json('GET', '/api/tasks', {
    'status': 'ok', 'error': null,
    'items': [{'uid': 't1', 'provider': 'hub_tasks', 'account': 'hub', 'title': 'Müll rausbringen', 'due': '2026-10-19', 'list_kind': 'family', 'status': 'open'}],
  });
  b.json('GET', '/api/shopping', {
    'status': 'ok', 'error': null,
    'groups': [{'key': 'manual', 'items': [{'uid': 's1', 'summary': 'Milch', 'status': 'needs_action'}]}],
  });
  b.json('PATCH', '/api/shopping/s1', {'uid': 's1', 'summary': 'Milch', 'status': 'completed'});
  b.json('GET', '/api/calendar/events', [
    {'id': 1, 'source': 'hub', 'title': 'Zahnarzt', 'start': '2026-10-19T15:00:00', 'end': '2026-10-19T16:00:00', 'all_day': false},
  ]);
  if (layout != null) b.json('GET', '/api/me/today-layout', layout);
  return b;
}

Future<(FakeBackend, _FakeScreen)> _show(WidgetTester tester, FakeBackend b,
    {DateTime Function()? now, Size size = const Size(1280, 800)}) async {
  await setScreenSize(tester, size);
  final screen = _FakeScreen();
  await tester.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(b.api()), screenControlProvider.overrideWithValue(screen)],
    child: MaterialApp(
      locale: const Locale('de', 'DE'),
      home: KioskScreen(now: now ?? () => DateTime(2026, 10, 19, 9, 41, 50)),
    ),
  ));
  await tester.pumpAndSettle();
  return (b, screen);
}

/// The whole app on the demo server, as after a restart of the tablet.
Future<_FakeScreen> _app(WidgetTester tester, {Map<String, Object> saved = const {}}) async {
  SharedPreferences.setMockInitialValues({languagePrefKey: 'de', ...saved});
  await setScreenSize(tester, const Size(1280, 800));
  final screen = _FakeScreen();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWith((ref) => demoApiClient(backend: DemoBackend())),
      screenControlProvider.overrideWithValue(screen),
    ],
    child: const FamilienhubApp(),
  ));
  await tester.pumpAndSettle();
  return screen;
}

void main() {
  setUp(setUpTestEnv);
  tearDown(() => setAppLanguage('de'));

  group('page', () {
    testWidgets('shows clock, weather and cards, but no navigation', (tester) async {
      await _show(tester, _wall());
      expect(find.text('09:41'), findsOneWidget);
      expect(find.text('Montag, 19. Oktober'), findsOneWidget);
      expect(find.text('12 °C · Bewölkt'), findsOneWidget);
      expect(find.text('Zahnarzt'), findsOneWidget);
      expect(find.text('15:00 – 16:00'), findsOneWidget);
      expect(find.text('Müll rausbringen'), findsOneWidget);
      expect(find.text('Milch'), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(HubNavBar), findsNothing);
    });

    testWidgets('keeps the screen on while it is shown', (tester) async {
      final (_, screen) = await _show(tester, _wall());
      expect((screen.on, screen.full), (true, true));
      await tester.pumpWidget(const SizedBox());
      expect((screen.on, screen.full), (false, false));
    });

    testWidgets('a guest ticks off shopping, tasks stay locked', (tester) async {
      final (b, _) = await _show(tester, _wall());
      Checkbox box(String key) => tester.widget(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Checkbox)));
      expect(box('kiosk-tasks').onChanged, isNull);
      // The page is enlarged: the tap has to land on the right spot anyway
      await tester.tap(find.descendant(of: find.byKey(const Key('kiosk-shopping')), matching: find.byType(Checkbox)));
      await tester.pumpAndSettle();
      expect(b.requests.where((r) => r.method != 'GET').map((r) => '${r.method} ${r.url.path}'), ['PATCH /api/shopping/s1']);
    });

    testWidgets('a child ticks off tasks', (tester) async {
      await _show(tester, _wall(role: 'child'));
      final box = tester.widget<Checkbox>(
          find.descendant(of: find.byKey(const Key('kiosk-tasks')), matching: find.byType(Checkbox)));
      expect(box.onChanged, isNotNull);
    });

    testWidgets('the clock moves on and the data is read again every minute', (tester) async {
      var now = DateTime(2026, 10, 19, 23, 59, 50);
      final (b, _) = await _show(tester, _wall(), now: () => now);
      int reads() => b.sent('GET', '/api/today').length;
      final before = reads();
      now = DateTime(2026, 10, 20, 0, 0, 0);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('00:00'), findsOneWidget);
      expect(find.text('Dienstag, 20. Oktober'), findsOneWidget);
      expect(reads(), before + 1);
      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(reads(), before + 2);
    });

    testWidgets('without the network the last data stays and says so', (tester) async {
      var now = DateTime(2026, 10, 19, 9, 41, 50);
      final (b, _) = await _show(tester, _wall(), now: () => now);
      b.offline = true;
      now = DateTime(2026, 10, 19, 9, 42);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('Milch'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off), findsOneWidget);
    });

    testWidgets('follows the saved arrangement of Today', (tester) async {
      await _show(tester, _wall(layout: {
        'source': 'family',
        'cards': [{'id': 'shopping'}, {'id': 'events'}, {'id': 'tasks', 'visible': false}],
      }));
      expect(find.byKey(const Key('kiosk-tasks')), findsNothing);
      expect(tester.getTopLeft(find.byKey(const Key('kiosk-shopping'))).dx,
          lessThan(tester.getTopLeft(find.byKey(const Key('kiosk-events'))).dx));
    });

    testWidgets('a plugin card leads nowhere', (tester) async {
      await _show(tester, _wall(pluginCards: [
        {'key': 'plugin:recap:monat', 'plugin': 'recap', 'id': 'monat', 'title': 'Rückblick', 'lines': [{'text': 'Oktober ist da'}], 'page': {'id': 'recaps', 'path': ''}},
      ]));
      expect(find.text('Oktober ist da'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      await tester.tap(find.text('Oktober ist da'));
      await tester.pumpAndSettle();
      expect(find.byType(KioskScreen), findsOneWidget);
    });

    testWidgets('fills the screen and is enlarged as chosen', (tester) async {
      Future<Rect> clock(double scale) async {
        SharedPreferences.setMockInitialValues({'kiosk_scale': scale});
        await _show(tester, _wall());
        expect(tester.getRect(find.byKey(const Key('kiosk-cards'))).right, moreOrLessEquals(1280, epsilon: 1));
        expect(tester.getRect(find.byKey(const Key('kiosk-cards'))).bottom, moreOrLessEquals(800, epsilon: 1));
        final rect = tester.getRect(find.text('09:41'));
        await tester.pumpWidget(const SizedBox());
        return rect;
      }

      final normal = await clock(1);
      final large = await clock(2);
      expect(large.width / normal.width, moreOrLessEquals(2, epsilon: 0.05));
    });

    for (final size in const [Size(1280, 800), Size(800, 1280), Size(600, 960), Size(1920, 1080)]) {
      testWidgets('fits ${size.width.round()} x ${size.height.round()} at every size', (tester) async {
        for (final scale in KioskState.scales) {
          SharedPreferences.setMockInitialValues({'kiosk_scale': scale});
          await _show(tester, _wall(), size: size);
          expect(tester.takeException(), isNull, reason: '$scale');
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });

  testWidgets('cards go into the shortest column, empty ones take no space', (tester) async {
    await setScreenSize(tester, const Size(412, 800));
    Widget card(String name, double height) => SizedBox(key: Key(name), height: height);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: Masonry(columns: 2, children: [card('a', 300), card('b', 100), card('none', 0), card('c', 50), card('d', 200)]),
      ),
    ));
    Offset at(String name) => tester.getTopLeft(find.byKey(Key(name)));
    expect(at('a'), Offset.zero);
    expect(at('b'), const Offset(212, 0));
    expect(at('c'), const Offset(212, 112));
    expect(at('d'), const Offset(212, 174));
    expect(tester.getSize(find.byKey(const Key('d'))).width, 200);
    expect(tester.getSize(find.byType(Masonry)).height, 374);
  });

  group('start and leave', () {
    testWidgets('started from the settings, survives a restart, left with a long press on the clock', (tester) async {
      final screen = await _app(tester);
      expect(find.byType(MainShell), findsOneWidget);
      await tester.tap(find.text('Mehr'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('more-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-kiosk')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('kiosk-account-hint')), findsOneWidget); // the demo is signed in as an admin
      await tester.scrollUntilVisible(find.byKey(const Key('kiosk-start')), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.byKey(const Key('kiosk-start')));
      await tester.pumpAndSettle();
      expect(find.byType(KioskScreen), findsOneWidget);
      expect(find.byType(MainShell), findsNothing);
      expect(screen.on, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(KioskNotifier.activeKey), isTrue);

      // The back button does not leave
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(KioskScreen), findsOneWidget);

      await tester.longPress(find.byKey(const Key('kiosk-clock')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('kiosk-exit-pin')), findsNothing);
      await tester.tap(find.byKey(const Key('kiosk-exit-confirm')));
      await tester.pumpAndSettle();
      expect(find.byType(MainShell), findsOneWidget);
      expect(screen.on, isFalse);
      expect(prefs.getBool(KioskNotifier.activeKey), isFalse);
    });

    testWidgets('a restarted tablet opens the kiosk right away', (tester) async {
      await _app(tester, saved: {KioskNotifier.activeKey: true});
      expect(find.byType(KioskScreen), findsOneWidget);
      expect(find.byType(MainShell), findsNothing);
    });

    testWidgets('with a PIN only the PIN leaves', (tester) async {
      await _app(tester, saved: {KioskNotifier.activeKey: true});
      final container = ProviderScope.containerOf(tester.element(find.byType(KioskScreen)));
      await container.read(kioskProvider.notifier).setPin('2468');
      await tester.longPress(find.byKey(const Key('kiosk-clock')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('kiosk-exit-pin')), '1111');
      await tester.tap(find.byKey(const Key('kiosk-exit-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Falsche PIN'), findsOneWidget);
      expect(find.byType(KioskScreen), findsOneWidget);
      await tester.enterText(find.byKey(const Key('kiosk-exit-pin')), '2468');
      await tester.tap(find.byKey(const Key('kiosk-exit-confirm')));
      await tester.pumpAndSettle();
      expect(find.byType(MainShell), findsOneWidget);
    });
  });

  group('PIN', () {
    test('is stored as a salted hash and survives a restart', () async {
      final first = KioskNotifier();
      await pumpEventQueue();
      await first.setPin('1234');
      final prefs = await SharedPreferences.getInstance();
      expect(jsonEncode([for (final k in prefs.getKeys()) prefs.get(k)]), isNot(contains('1234')));
      final second = KioskNotifier();
      await pumpEventQueue();
      expect(second.checkPin('1234'), PinResult.ok);
      expect(second.checkPin('4321'), PinResult.wrong);
    });

    test('pauses after five wrong attempts', () async {
      var now = DateTime(2026, 10, 19, 12);
      final kiosk = KioskNotifier(now: () => now);
      await pumpEventQueue();
      await kiosk.setPin('1234');
      for (var i = 1; i < KioskNotifier.maxAttempts; i++) {
        expect(kiosk.checkPin('0000'), PinResult.wrong);
      }
      expect(kiosk.checkPin('0000'), PinResult.locked);
      expect(kiosk.checkPin('1234'), PinResult.locked); // even the right one has to wait
      now = now.add(KioskNotifier.pause);
      expect(kiosk.checkPin('1234'), PinResult.ok);
    });

    test('needs 4 to 8 digits', () {
      expect(['1234', '12345678'].every(KioskNotifier.validPin), isTrue);
      expect(['', '123', '123456789', '12a4'].any(KioskNotifier.validPin), isFalse);
    });
  });

  group('what the cards list', () {
    final now = DateTime(2026, 10, 19, 12);
    CalendarEvent event(String title, DateTime start, [DateTime? end, bool allDay = false]) =>
        CalendarEvent(title: title, start: start, end: end, allDay: allDay);

    test('events: past ones are gone, long ones are listed once', () {
      final days = kioskEvents([
        event('Vorbei', DateTime(2026, 10, 19, 8), DateTime(2026, 10, 19, 9)),
        event('Nachher', DateTime(2026, 10, 19, 15), DateTime(2026, 10, 19, 16)),
        event('Ferien', DateTime(2026, 10, 17), DateTime(2026, 10, 31), true),
        event('Kino', DateTime(2026, 10, 21, 20)),
        event('In zwei Wochen', DateTime(2026, 11, 2, 10)),
      ], now);
      expect(days.map((d) => (d.$1.day, d.$2.map((e) => e.title).join(','))), [(19, 'Ferien,Nachher'), (21, 'Kino')]);
    });

    test('events: not more than fit', () {
      final many = [for (var i = 0; i < 30; i++) event('E$i', DateTime(2026, 10, 19 + i % 5, 13 + i ~/ 5))];
      expect(kioskEvents(many, now, limit: 10).expand((d) => d.$2).length, 10);
    });

    test('tasks: due first, nothing twice, far away ones later', () {
      Task task(String uid, [DateTime? due, bool done = false]) => Task(uid: uid, title: uid, due: due, done: done);
      final mine = task('mine', DateTime(2026, 10, 19));
      expect(
        kioskTasks([mine], [
          task('no date'), mine, task('done', DateTime(2026, 10, 19), true),
          task('late', DateTime(2026, 10, 10)), task('next month', DateTime(2026, 11, 20)),
        ], now).map((t) => t.uid),
        ['late', 'mine', 'no date'],
      );
    });

    test('meal plan: the next days may reach into the next week', () {
      expect(kioskMealWeeks(DateTime(2026, 10, 19)), ['2026-W43']);
      expect(kioskMealWeeks(DateTime(2026, 10, 24)), ['2026-W43', '2026-W44']);
    });

    test('order: own arrangement first, otherwise events on top', () {
      expect(kioskOrder(TodayLayout.builtin, ['plugin:x']).first, 'events');
      const own = TodayLayout([TodayCard('meals'), TodayCard('events', visible: false)], source: 'user');
      expect(kioskOrder(own, const []), ['meals']);
    });
  });
}
