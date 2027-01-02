import 'package:familienhub/screens/meals/recipe_import_screen.dart';
import 'package:familienhub/screens/meals/recipes_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// Mealie keeps the recipe book: its recipes stand in the list, imported ones are stored there.
void main() {
  setUp(setUpTestEnv);

  const link = 'https://kochen.example.test/rezept/1';
  final day = DateTime(2027, 1, 4);

  Map<String, dynamic> book({String status = 'ok', String? error, List<Map<String, dynamic>>? items}) => {
        'source': 'mealie', 'name': 'Mealie', 'status': status, 'error': error,
        'items': items ??
            [{'id': 'r-9', 'title': 'Hefezopf', 'minutes': 230, 'servings': 2, 'image': null, 'url': 'https://mealie.test/r/hefezopf'}],
      };

  FakeBackend backend(Map<String, dynamic>? sourceBook) {
    final b = FakeBackend();
    addDefaults(b);
    b.json('GET', '/api/recipes', [
      {'id': 5, 'title': 'Linsencurry', 'ingredients': [], 'servings': 4, 'prep_minutes': 30},
      {'id': 6, 'title': 'apfelkuchen', 'ingredients': [], 'servings': 8},
    ]);
    if (sourceBook != null) b.json('GET', '/api/recipe-sources/book', sourceBook);
    b.json('GET', '/api/recipe-sources/mealie/recipes/r-9', {'status': 'ok', 'error': null, 'id': 'r-9', 'source': 'mealie',
      'title': 'Hefezopf', 'image': null, 'minutes': 230, 'servings': 2, 'ingredients': ['500 g Mehl'], 'steps': ['Kneten'],
      'url': 'https://mealie.test/r/hefezopf'});
    b.json('POST', '/api/recipe-sources/mealie/plan', {'recipe_id': 'r-9'});
    return b;
  }

  List<String> titles(WidgetTester tester) =>
      [for (final t in tester.widgetList<ListTile>(find.byType(ListTile))) if (t.title case Text(:final data?)) data];

  Future<void> open(WidgetTester tester, FakeBackend b, Widget screen) async {
    await setScreenSize(tester, const Size(420, 1400));
    await tester.pumpWidget(appWith(b.api(), screen));
    await tester.pumpAndSettle();
  }

  testWidgets('recipes of hub and Mealie in one list, Mealie opens in the quick view without hub editing', (tester) async {
    final b = backend(book());
    await open(tester, b, const RecipesScreen());
    expect(titles(tester), ['apfelkuchen', 'Hefezopf', 'Linsencurry']);
    expect(find.text('2 Portionen · 230 Min. · Mealie'), findsOneWidget);

    await tester.tap(find.text('Hefezopf'));
    await tester.pumpAndSettle();
    expect(find.text('•  500 g Mehl'), findsOneWidget);
    expect(find.text('In Mealie öffnen'), findsOneWidget);
    expect(find.byKey(const Key('recipe-quick-edit')), findsNothing);
  });

  testWidgets('the search asks both', (tester) async {
    final b = backend(book());
    await open(tester, b, const RecipesScreen());
    await tester.enterText(find.byType(TextField), 'zopf');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(b.sent('GET', '/api/recipes').last.url.queryParameters['q'], 'zopf');
    expect(b.sent('GET', '/api/recipe-sources/book').last.url.queryParameters['q'], 'zopf');
  });

  testWidgets('a Mealie recipe from the book is planned in Mealie', (tester) async {
    final b = backend(book());
    await open(tester, b, RecipesScreen(pickFor: day));
    await tester.tap(find.text('Hefezopf'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recipe-plan')));
    await tester.pumpAndSettle();
    expect(bodyOf(b.sent('POST', '/api/recipe-sources/mealie/plan').single), {'date': '2027-01-04', 'recipe_id': 'r-9'});
  });

  testWidgets('Mealie down: hub recipes stay, the reason is shown', (tester) async {
    await open(tester, backend(book(status: 'unavailable', error: 'Mealie nicht erreichbar', items: [])), const RecipesScreen());
    expect(find.text('Mealie nicht erreichbar'), findsOneWidget);
    expect(find.text('Linsencurry'), findsOneWidget);
  });

  testWidgets('an older server without the book endpoint shows the hub recipes', (tester) async {
    await open(tester, backend(null), const RecipesScreen());
    expect(titles(tester), ['apfelkuchen', 'Linsencurry']);
  });

  testWidgets('an imported recipe is stored in Mealie, the app says so and lists it', (tester) async {
    final b = backend(book(items: []));
    final draft = {'title': 'Hefezopf', 'ingredients': ['500 g Mehl'], 'instructions': 'Kneten', 'servings': 2, 'source_url': link};
    b.json('POST', '/api/recipes/import/preview', {'status': 'ok', 'recipe': draft});
    b.on('POST', '/api/recipes', (_) {
      b.json('GET', '/api/recipe-sources/book', book());
      return jsonResponse({...draft, 'id': null, 'source': 'mealie', 'source_name': 'Mealie', 'recipe_id': 'r-9'});
    });
    await open(tester, b, const RecipesScreen());
    expect(find.text('Hefezopf'), findsNothing);
    await tester.tap(find.byKey(const Key('recipe-import')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('import-link')), link);
    await tester.tap(find.byKey(const Key('import-read')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recipe-save')));
    await tester.pumpAndSettle();
    expect(find.byType(RecipeImportScreen), findsNothing);
    expect(find.text('In Mealie gespeichert'), findsOneWidget);
    expect(find.text('Hefezopf'), findsOneWidget);
  });
}
