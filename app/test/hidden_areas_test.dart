import 'dart:convert';

import 'package:familienhub/models/modules.dart';
import 'package:familienhub/screens/admin/admin_areas_screen.dart';
import 'package:familienhub/screens/main_shell.dart';
import 'package:familienhub/screens/more/more_screen.dart';
import 'package:familienhub/screens/today/today_layout_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Map<String, dynamic> _modules([List<String>? hidden]) => {
      'modules': {for (final m in ['today', 'reminders', 'meals', 'tasks', 'calendar', 'shopping']) m: {'enabled': true}},
      'plugins': [],
      if (hidden != null) 'hidden': hidden,
    };

FakeBackend _backend([List<String>? hidden]) {
  final b = FakeBackend();
  addDefaults(b);
  b.json('GET', '/api/modules', _modules(hidden));
  b.json('GET', '/api/stars/me', {'enabled': true, 'balance': 3, 'pending': 0, 'next_reward': null});
  return b;
}

const _more = ['more-reminders', 'more-birthdays', 'more-timetable', 'more-stars'];

void main() {
  setUp(setUpTestEnv);

  test('an older server hides nothing, unknown areas are ignored', () {
    final old = AppModules.fromJson(_modules());
    expect(AppModules.hideable.every(old.shows), isTrue);
    expect(AppModules.fromJson(_modules(['stars', 'today', 'x'])).hidden, {'stars'});
  });

  testWidgets('More shows every area without a setting', (tester) async {
    await setScreenSize(tester, const Size(420, 1800));
    await tester.pumpWidget(appWith(_backend().api(), const MoreScreen()));
    await tester.pumpAndSettle();
    for (final k in _more) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
  });

  testWidgets('hidden areas are gone from More', (tester) async {
    await setScreenSize(tester, const Size(420, 1800));
    await tester.pumpWidget(appWith(_backend(['reminders', 'birthdays', 'timetable', 'stars']).api(), const MoreScreen()));
    await tester.pumpAndSettle();
    for (final k in _more) {
      expect(find.byKey(Key(k)), findsNothing, reason: k);
    }
    expect(find.byKey(const Key('more-settings')), findsOneWidget);
  });

  testWidgets('hidden areas leave the tab bar and Today', (tester) async {
    await setScreenSize(tester, const Size(420, 2400));
    final b = _backend(['meals', 'stars']);
    await tester.pumpWidget(appWith(b.api(), const MainShell(startPush: false)));
    await tester.pumpAndSettle();
    expect(find.text('Essen'), findsNothing);
    expect(find.text('Einkauf'), findsWidgets);
    expect(find.byKey(const Key('today-tasks')), findsOneWidget);
    expect(find.byKey(const Key('today-meals')), findsNothing);
    expect(find.byKey(const Key('today-stars')), findsNothing);
  });

  testWidgets('the Today editor does not offer hidden areas', (tester) async {
    await setScreenSize(tester, const Size(420, 2400));
    await tester.pumpWidget(appWith(_backend(['birthdays']).api(), const MainShell(startPush: false)));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(MainShell));
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TodayLayoutEditor()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('layout-visible-birthdays')), findsNothing);
    expect(find.byKey(const Key('layout-visible-reminders')), findsOneWidget);
  });

  testWidgets('a switch saves the areas and shows the new state', (tester) async {
    await setScreenSize(tester, const Size(420, 1200));
    final b = _backend(['stars']);
    b.json('PUT', '/api/admin/hidden-areas', {'hidden': ['timetable', 'stars']});
    await tester.pumpWidget(appWith(b.api(), const AdminAreasScreen()));
    await tester.pumpAndSettle();
    SwitchListTile tile(String a) => tester.widget(find.byKey(Key('area-$a')));
    expect(tile('stars').value, isFalse);
    expect(tile('timetable').value, isTrue);

    b.json('GET', '/api/modules', _modules(['timetable', 'stars']));
    await tester.tap(find.byKey(const Key('area-timetable')));
    await tester.pumpAndSettle();
    final sent = b.sent('PUT', '/api/admin/hidden-areas').single;
    expect((jsonDecode(sent.body) as Map)['hidden'], unorderedEquals(['stars', 'timetable']));
    expect(tile('timetable').value, isFalse);
  });

  testWidgets('a failed save keeps the switch', (tester) async {
    await setScreenSize(tester, const Size(420, 1200));
    final b = _backend();
    b.json('PUT', '/api/admin/hidden-areas', {'detail': 'nope'}, status: 500);
    await tester.pumpWidget(appWith(b.api(), const AdminAreasScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('area-meals')));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('area-meals'))).value, isTrue);
  });
}
