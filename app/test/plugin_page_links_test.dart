import 'package:familienhub/screens/more/plugin_pages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a link is fresh for ten minutes and carries the sub-path', () {
    var now = DateTime(2026, 11, 28, 20);
    final links = PluginPageLinks(now: () => now);
    expect(links.fresh('advent', 'calendar'), isNull);

    links.put('advent', 'calendar', Uri.parse('https://hub.example/plugin-pages/tok/'));
    expect(links.fresh('advent', 'calendar').toString(), 'https://hub.example/plugin-pages/tok/');
    expect(links.fresh('advent', 'calendar', path: 'open/3').toString(), 'https://hub.example/plugin-pages/tok/open/3');
    expect(links.fresh('advent', 'calendar', path: '/a b/').toString(), 'https://hub.example/plugin-pages/tok/a%20b');
    expect(links.fresh('recap', 'recaps'), isNull);

    now = now.add(const Duration(minutes: 9, seconds: 59));
    expect(links.fresh('advent', 'calendar'), isNotNull);
    now = now.add(const Duration(seconds: 1));
    expect(links.fresh('advent', 'calendar'), isNull);
  });
}
