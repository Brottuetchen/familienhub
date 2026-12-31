import 'package:familienhub/demo/demo_backend.dart';
import 'package:familienhub/demo/demo_frame.dart';
import 'package:familienhub/l10n/l10n.dart';
import 'package:familienhub/main.dart';
import 'package:familienhub/main_demo.dart';
import 'package:familienhub/models/meals.dart';
import 'package:familienhub/models/list_template.dart';
import 'package:familienhub/models/task.dart';
import 'package:familienhub/providers/providers.dart';
import 'package:familienhub/providers/theme_provider.dart';
import 'package:familienhub/services/api_client.dart';
import 'package:familienhub/services/api_exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  setUp(setUpTestEnv);

  // Tuesday, close to a year change: weeks and birthdays have to cross it
  final now = DateTime(2026, 12, 29, 9);
  late ApiClient api;
  setUp(() => api = demoApiClient(backend: DemoBackend(clock: () => now)));

  group('demo backend', () {
    test('Today shows the family', () async {
      final today = (await api.today()).data;
      expect(today.tasks.items.map((t) => t.title),
          ['Müll rausbringen', 'Geschenk für Oma besorgen', 'Zahnarzttermin ausmachen']);
      expect(today.events.map((e) => e.title), ['Schwimmkurs Mia', 'Kaffee mit den Nachbarn']);
      expect(today.meals.single.title, 'Gemüselasagne');
      expect(today.birthdays.single.whenText, contains('Oma'));
      expect(today.birthdays.single.turns, 2027 - 1955);
      expect(today.timetable.single.entries.map((e) => e.title), ['Mathe', 'Deutsch', 'Kunst', 'Flöte']);
      expect(today.house.items, isNotEmpty);
      expect(today.shoppingOpen, 7);
      expect(today.notificationsUnread, 2);
    });

    test('data follows the app language', () async {
      setAppLanguage('en');
      expect((await api.today()).data.meals.single.title, 'Vegetable lasagne');
      expect((await api.themes()).length, 5);
    });

    test('a household task goes to the next person when it is done', () async {
      final bins = (await api.tasks(TaskView.family)).data.items.firstWhere((t) => t.rotation.isNotEmpty);
      await api.completeTask(bins.uid, provider: bins.provider, account: bins.account);
      final after = (await api.tasks(TaskView.family)).data.items.where((t) => t.title == bins.title).toList();
      expect(after.map((t) => (t.done, t.assignee, t.due)), [(true, 1, DateTime(2026, 12, 29)), (false, 2, DateTime(2027, 1, 5))]);
    });

    test('tasks can be created, changed and deleted', () async {
      final task = (await api.createTask(title: 'Neu', due: now, meId: 1))!;
      await api.updateTask(task, title: 'Neuer', notes: 'x', due: null);
      Future<List<Task>> mine() async => (await api.tasks(TaskView.mine)).data.items.where((t) => t.uid == task.uid).toList();
      expect((await mine()).map((t) => (t.title, t.notes, t.due)), [('Neuer', 'x', null)]);
      await api.deleteTask(task.uid, provider: task.provider, account: task.account);
      expect(await mine(), isEmpty);
      await api.createTask(title: 'Für Sam', assigneeId: 2, meId: 1);
      expect((await api.tasks(TaskView.fromMe)).data.items.map((t) => t.title), contains('Für Sam'));
    });

    test('shopping: add once, tick off, delete', () async {
      await api.addShoppingItem('Käse');
      await api.addShoppingItem('käse');
      var items = (await api.shopping()).data.groups.single.items;
      expect(items.where((i) => i.summary.toLowerCase() == 'käse').length, 1);
      final cheese = items.firstWhere((i) => i.summary == 'Käse');
      await api.setShoppingDone(cheese.uid, true);
      items = (await api.shopping()).data.groups.single.items;
      expect(items.firstWhere((i) => i.uid == cheese.uid).done, isTrue);
      expect(await api.shoppingRecent(), contains('Käse'));
      await api.deleteShoppingItem(cheese.uid);
      expect((await api.shopping()).data.groups.single.items.any((i) => i.uid == cheese.uid), isFalse);
    });

    test('meal plan: a planned recipe puts its ingredients on the list', () async {
      final soup = (await api.recipes(query: 'suppe')).single;
      expect((await api.recipeDetails('hub', '${soup.id}')).steps.length, 2);
      await api.planRecipe(DateTime(2027, 1, 6), soup.id!);
      final week = (await api.meals(isoWeekOf(DateTime(2027, 1, 6)))).data;
      expect(week.days.map((d) => d.date), [for (var i = 4; i < 11; i++) DateTime(2027, 1, i)]);
      expect(week.days[2].entries.single.title, 'Linsensuppe');
      expect(await api.mealsToShoppingList(start: DateTime(2027, 1, 6), end: DateTime(2027, 1, 6)), l10n.ingredientsAdded(4));
      final lentils = (await api.shopping()).data.groups.single.items.firstWhere((i) => i.summary == '250 g rote Linsen');
      expect(lentils.recipes, ['Linsensuppe']);
      expect(await api.recipeToShopping(soup.id!), 0); // already on the list
      expect((await api.saveRecipe(const HubRecipe(title: 'Toast', ingredients: ['Brot']))).id, isNotNull);
    });

    test('calendar: series, birthdays, own events across the year change', () async {
      final events = (await api.eventsRange(DateTime(2026, 12, 28), 14)).data;
      expect(events.where((e) => e.title == 'Schwimmkurs Mia').map((e) => e.start),
          [DateTime(2026, 12, 29, 16), DateTime(2027, 1, 5, 16)]);
      expect(events.singleWhere((e) => e.title == 'Oma').start, DateTime(2027, 1, 2));
      await api.createEvent(title: 'Kino', start: DateTime(2027, 1, 1, 20), end: DateTime(2027, 1, 1, 22), allDay: false, alarmMinutes: 30);
      Future<List<String>> firstOfJanuary() async =>
          [for (final e in (await api.eventsRange(DateTime(2027, 1, 1), 1)).data) '${e.title} ${e.start!.hour}'];
      expect(await firstOfJanuary(), contains('Kino 20'));
      final cinema = (await api.eventsRange(DateTime(2027, 1, 1), 1)).data.firstWhere((e) => e.title == 'Kino');
      expect((cinema.source, cinema.alarmMinutes), ('hub', 30));
      await api.updateEvent(cinema, title: 'Theater', start: DateTime(2027, 1, 1, 19), end: DateTime(2027, 1, 1, 22), allDay: false);
      expect(await firstOfJanuary(), contains('Theater 19'));
      await api.deleteEvent(cinema.id!);
      expect((await firstOfJanuary()).where((t) => t.startsWith('Theater')), isEmpty);
      expect((await api.calendars()).where((c) => c.writable).map((c) => c.id), ['hub']);
    });

    test('reminders: a series moves on, a single one is gone', () async {
      await api.createReminder('Einmal', DateTime(2026, 12, 29, 12));
      final before = await api.reminders();
      final once = before.firstWhere((r) => r.title == 'Einmal'), weekly = before.firstWhere((r) => r.recurrence == 'weekly');
      expect(once.dueAt, DateTime(2026, 12, 29, 12));
      await api.completeReminder(once.id);
      await api.completeReminder(weekly.id);
      final after = await api.reminders();
      expect(after.any((r) => r.id == once.id), isFalse);
      expect(after.firstWhere((r) => r.id == weekly.id).dueAt, DateTime(2027, 1, 5, 20));
    });

    test('kids mode: approving a reward costs stars, confirming a task pays them', () async {
      final before = await api.starsOverview(parent: true);
      expect((before.people.single.balance, before.people.single.available), (34, 24));
      await api.decideRewardRequest(before.requests.single.id, approve: true);
      await api.decideStarEntry(before.awards.single.id, confirm: true);
      final after = await api.starsOverview(parent: true);
      expect((after.people.single.balance, after.people.single.available), (27, 27));
      expect([...after.requests, ...after.awards], isEmpty);
      expect(after.me.pending, 0);
      await expectLater(api.adjustStars(3, -100, 'zu viel'), throwsA(isA<ApiException>()));
    });

    test('birthdays, gifts, timetable, templates, lists, house', () async {
      final grandma = (await api.birthdays()).first;
      await api.addGiftIdea(grandma.id, 'Tee');
      expect((await api.giftIdeas(grandma.id)).map((g) => g.text), ['Kochbuch', 'Tee']);

      expect((await api.timetableWeek(3, now)).days.first.date, DateTime(2026, 12, 28));
      expect(await api.copyTimetableDay(3, week: 'all', from: 0, to: [5]), 4);
      expect((await api.timetableWeek(3, now)).days[5].entries.length, 4);
      expect((await api.timetable(3)).canEdit, isTrue);

      final template = (await api.templates()).first;
      final applied = await api.applyTemplateToShopping(template.id);
      expect((applied.added, applied.skipped), (4, 0));
      await api.saveTemplate(null, 'Neu', const [TemplateItem(name: 'A', note: 'B')]);
      expect((await api.templates()).last.items.single.note, 'B');

      final list = await api.createNamedList('shopping', 'Party');
      await api.addNamedItem(list['id'] as int, 'Chips');
      expect((await api.namedLists('shopping', withItems: true)).map((l) => l['name']), ['Baumarkt', 'Party']);

      expect((await api.houseAction('light.garden', 'turn_on'))!.state, 'on');
    });

    test('what needs a server says so', () async {
      await expectLater(api.createApiToken('x'), throwsA(isA<ApiException>()
          .having((e) => (e.statusCode, e.message), 'answer', (501, l10n.demoNotAvailable))));
      expect(await api.vapidPublicKey(), isNull); // no push prompt
      expect(await api.caldavAccount(), isNull);
    });
  });

  group('demo app', () {
    Future<void> settle(WidgetTester tester) =>
        tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));

    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      testWidgets('opens every area without an error at ${size.width.round()} px', (tester) async {
        await setScreenSize(tester, size);
        await tester.pumpWidget(const DemoApp());
        await settle(tester);
        expect(find.textContaining('Alex'), findsWidgets);
        expect(find.text(l10n.demoBanner), findsOneWidget);
        final container = ProviderScope.containerOf(tester.element(find.byType(AuthGate)));
        for (final tab in AppTab.values) {
          container.read(tabProvider.notifier).state = tab;
          await settle(tester);
          expect(tester.takeException(), isNull, reason: tab.name);
        }
        for (final entry in ['more-profile', 'more-reminders', 'more-birthdays', 'more-timetable', 'more-stars', 'more-settings', 'more-feedback']) {
          await tester.scrollUntilVisible(find.byKey(Key(entry)), 200, scrollable: find.byType(Scrollable).first);
          await tester.tap(find.byKey(Key(entry)));
          await settle(tester);
          expect(tester.takeException(), isNull, reason: entry);
          expect(find.textContaining(l10n.demoNotAvailable), findsNothing, reason: entry);
          await tester.pageBack();
          await settle(tester);
        }
      });
    }

    testWidgets('language switch and start over', (tester) async {
      await setScreenSize(tester, const Size(390, 844));
      await tester.pumpWidget(const DemoApp());
      await settle(tester);
      ProviderContainer container() => ProviderScope.containerOf(tester.element(find.byType(AuthGate)));
      final api = container().read(apiClientProvider);
      await api.addShoppingItem('Nur kurz');
      await container().read(languageChoiceProvider.notifier).select('en');
      await settle(tester);
      expect(find.text('Demo with a made-up family. Nothing is saved.'), findsOneWidget);
      container().read(tabProvider.notifier).state = AppTab.shopping;
      await settle(tester);
      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('Nur kurz'), findsOneWidget);

      await tester.tap(find.byKey(const Key('demo-restart')));
      await settle(tester);
      expect(container().read(tabProvider), AppTab.today);
      expect((await container().read(apiClientProvider).shopping()).data.groups.single.items.any((i) => i.summary == 'Nur kurz'), isFalse);
    });

    test('the installation guide is on the project website', () {
      expect(demoInstallUri.host, 'brottuetchen.github.io');
    });
  });
}
