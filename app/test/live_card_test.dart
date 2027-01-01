// Cards that do something: a switch, a moving picture, the full width, a refresh of their own.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:familienhub/models/plugin_card.dart';
import 'package:familienhub/models/today.dart';
import 'package:familienhub/providers/providers.dart';
import 'package:familienhub/screens/main_shell.dart';
import 'package:familienhub/screens/today/live_picture.dart';
import 'package:familienhub/screens/today/plugin_card.dart';
import 'package:familienhub/screens/today/today_refresh.dart';
import 'package:familienhub/screens/today/today_screen.dart';
import 'package:familienhub/services/api_client.dart';
import 'package:familienhub/services/motion_jpeg.dart';
import 'package:familienhub/services/session_store.dart';
import 'package:familienhub/widgets/hub_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'helpers.dart';

// A grey 16x9 JPEG
final _grey = base64Decode(
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABsSFBcUERsXFhceHBsgKEIrKCUlKFE6PTBCYFVlZF9VXVtqeJmBanGQc1tdhbWGkJ6jq62rZ4C8ybqmx5moq6T/2wBDARweHigjKE4rK06kbl1upKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKT/wAARCAAJABADASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAT/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFAEBAAAAAAAAAAAAAAAAAAAAAP/EABQRAQAAAAAAAAAAAAAAAAAAAAD/2gAMAwEAAhEDEQA/AJAAf//Z');

Uint8List _jpeg(int fill, {int size = 40}) => Uint8List.fromList([0xFF, 0xD8, ...List.filled(size, fill), 0xFF, 0xD9]);

List<int> _part(List<int> picture, {bool length = true}) => [
      ...utf8.encode('--frame\r\nContent-Type: image/jpeg\r\n${length ? 'Content-Length: ${picture.length}\r\n' : ''}\r\n'),
      ...picture,
      ...utf8.encode('\r\n'),
    ];

Map<String, dynamic> _cam({required bool on, int? refresh}) => {
      'key': 'plugin:baby:cam', 'plugin': 'baby', 'plugin_name': 'Babyphon', 'id': 'cam', 'title': 'Babyphon', 'icon': 'child_care',
      'lines': on ? [] : [{'text': 'Aus'}],
      'switch': {'on': on, 'confirm_off': 'Babyphon wirklich ausschalten?'},
      if (on) 'live': true,
      if (on) 'wide': true,
      if (refresh != null) 'refresh': refresh,
    };

/// The fake backend plus one answer that does not end: the camera.
class _LiveClient extends http.BaseClient {
  final FakeBackend backend;
  final cameras = <StreamController<List<int>>>[];
  int closed = 0;
  int status = 200;
  _LiveClient(this.backend);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!request.url.path.endsWith('/live')) return backend.client.send(request);
    final camera = StreamController<List<int>>();
    cameras.add(camera);
    (request as http.AbortableRequest).abortTrigger!.whenComplete(() => closed++).ignore();
    return http.StreamedResponse(camera.stream, status);
  }
}

(FakeBackend, _LiveClient) _hub(Map<String, dynamic> card, {List<Object> more = const []}) {
  final b = FakeBackend();
  addDefaults(b);
  b.json('GET', '/api/today', {
    'date': '2026-10-14', 'events': [], 'tasks': {'status': 'ok', 'error': null, 'items': []}, 'meals': [],
    'shopping_open': 0, 'reminders': [], 'weather': null, 'plugin_cards': [card, ...more],
  });
  b.json('GET', '/api/me/today-layout', {
    'source': 'user',
    'cards': [for (final id in ['plugin:baby:cam', 'events', 'tasks']) {'id': id, 'visible': true, 'size': 'full'}],
  });
  return (b, _LiveClient(b));
}

Widget _app(http.Client client, Widget home) => ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(ApiClient(
            httpClient: client, store: MemorySessionStore(url: 'https://hub.test', access: 'token-1', refresh: 'refresh-1'))),
      ],
      child: MaterialApp(locale: const Locale('de', 'DE'), home: home),
    );

/// Delivers what the camera sends. Decoding happens outside the test's own clock, step by step.
Future<void> _picture(WidgetTester tester, StreamController<List<int>> camera, List<int> bytes) async {
  camera.add(bytes);
  for (var i = 0; i < 5; i++) {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  }
  await tester.pump();
}

void main() {
  setUp(setUpTestEnv);

  group('motion JPEG', () {
    Future<List<Uint8List>> cut(List<int> bytes, int chunk) => jpegFrames(Stream.fromIterable([
          for (var i = 0; i < bytes.length; i += chunk) bytes.sublist(i, i + chunk > bytes.length ? bytes.length : i + chunk),
        ])).toList();

    final inner = [0xFF, 0xD8, ...List.filled(9, 7), 0xFF, 0xD9]; // a thumbnail inside the picture
    final withThumb = Uint8List.fromList([0xFF, 0xD8, 1, 2, ...inner, 3, 4, 0xFF, 0xD9]);

    for (final chunk in [1, 7, 64, 100000]) {
      test('cuts the pictures whatever the chunks are ($chunk bytes)', () async {
        final pictures = [_jpeg(1), withThumb, _jpeg(3, size: 3000)];
        expect(await cut([for (final p in pictures) ..._part(p)], chunk), pictures);
        // without a length the last one stays open: nobody knows yet that it is complete
        expect(await cut([for (final p in pictures) ..._part(p, length: false)], chunk), pictures.take(2));
      });
    }

    test('a picture with a named length is there at once, not only with the next one', () async {
      expect(await cut(_part(_jpeg(1)), 10), [_jpeg(1)]);
    });
  });

  testWidgets('switching on asks nothing, shows the camera across both columns; switching off asks first', (tester) async {
    await setScreenSize(tester, const Size(800, 1280));
    final (b, live) = _hub(_cam(on: false));
    b.json('POST', '/api/plugin-cards/baby/cam/switch', {'items': [_cam(on: true)]});
    await tester.pumpWidget(_app(live, const TodayScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Aus'), findsOneWidget);
    expect(tester.getSize(find.byType(PluginCard)).width, lessThan(400));
    expect(live.cameras, isEmpty);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(bodyOf(b.sent('POST', '/api/plugin-cards/baby/cam/switch').single), {'on': true});
    expect(find.byType(LivePicture), findsOneWidget);
    expect(tester.getSize(find.byType(PluginCard)).width, greaterThan(700));
    expect(find.byKey(const Key('live-mark')), findsNothing); // no picture yet
    await _picture(tester, live.cameras.single, _part(_grey));
    expect(find.byKey(const Key('live-mark')), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('live-picture'))).aspectRatio, closeTo(16 / 9, 0.01));

    await tester.tap(find.byType(Switch));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Babyphon wirklich ausschalten?'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(b.sent('POST', '/api/plugin-cards/baby/cam/switch'), hasLength(1));

    b.json('POST', '/api/plugin-cards/baby/cam/switch', {'items': [_cam(on: false)]});
    await tester.tap(find.byType(Switch));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('card-switch-off')));
    await tester.pumpAndSettle();
    expect(bodyOf(b.sent('POST', '/api/plugin-cards/baby/cam/switch').last), {'on': false});
    expect(find.byType(LivePicture), findsNothing);
    expect(live.closed, 1, reason: 'the camera connection must not stay open');
  });

  testWidgets('a failed switch goes back and says why', (tester) async {
    final (b, live) = _hub(_cam(on: false));
    b.json('POST', '/api/plugin-cards/baby/cam/switch', {'detail': 'Home Assistant antwortet nicht'}, status: 502);
    await tester.pumpWidget(_app(live, const TodayScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.textContaining('Home Assistant antwortet nicht'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('a broken connection never looks live and connects again', (tester) async {
    final (_, live) = _hub(_cam(on: true));
    await tester.pumpWidget(_app(live, const Scaffold(body: LivePicture(plugin: 'baby', card: 'cam', label: 'Babyphon'))));
    await tester.pump();
    expect(live.cameras, hasLength(1));
    await _picture(tester, live.cameras.single, _part(_grey));
    expect(find.byKey(const Key('live-mark')), findsOneWidget);
    // then the picture freezes
    await tester.pump(LivePicture.stale);
    expect(find.byKey(const Key('live-lost')), findsOneWidget);
    expect(find.byKey(const Key('live-mark')), findsNothing);
    expect(live.closed, 1);
    await tester.pump(LivePicture.retryAfter);
    await tester.pump();
    expect(live.cameras, hasLength(2));
    // the server ends it
    await live.cameras.last.close();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('live-lost')), findsOneWidget);
    await tester.pump(LivePicture.retryAfter);
    await tester.pump();
    expect(live.cameras, hasLength(3));
    // a sleeping camera gets more time for its first picture
    await tester.pump(LivePicture.stale * 2);
    expect(live.cameras, hasLength(3));
    await tester.pump(LivePicture.firstPicture);
    await tester.pump(LivePicture.retryAfter);
    expect(live.cameras, hasLength(4));
  });

  testWidgets('the camera rests below another page and in the background', (tester) async {
    final (_, live) = _hub(_cam(on: true));
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(ApiClient(
            httpClient: live, store: MemorySessionStore(url: 'https://hub.test', access: 'token-1', refresh: 'refresh-1'))),
      ],
      child: MaterialApp(
          navigatorKey: nav, home: const Scaffold(body: LivePicture(plugin: 'baby', card: 'cam', label: 'Babyphon'))),
    ));
    await tester.pump();
    expect(live.cameras, hasLength(1));
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('darüber')))).ignore();
    await tester.pumpAndSettle();
    expect(live.closed, 1);
    nav.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(live.cameras, hasLength(2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(live.closed, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(live.cameras, hasLength(3));
  });

  testWidgets('a card with its own refresh follows what happens elsewhere; Today is read again every few minutes', (tester) async {
    final (b, live) = _hub(_cam(on: false, refresh: 10));
    b.json('GET', '/api/plugin-cards/baby', {'items': [_cam(on: false, refresh: 10)]});
    await tester.pumpWidget(_app(live, const TodayScreen()));
    await tester.pumpAndSettle();
    final before = b.sent('GET', '/api/today').length;
    await tester.pump(const Duration(seconds: 5));
    expect(b.sent('GET', '/api/plugin-cards/baby'), isEmpty);
    b.json('GET', '/api/plugin-cards/baby', {'items': [_cam(on: true, refresh: 10)]});
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(b.sent('GET', '/api/plugin-cards/baby'), hasLength(1));
    expect(find.byType(LivePicture), findsOneWidget); // switched on from another phone
    expect(b.sent('GET', '/api/today').length, before);
    for (var s = 0; s < TodayAutoRefresh.everything.inSeconds; s += 5) {
      await tester.pump(const Duration(seconds: 5));
    }
    expect(b.sent('GET', '/api/today').length, greaterThan(before));
  });

  test('the cards of one plugin are exchanged in place', () {
    PluginCardData card(String plugin, String id) => PluginCardData(key: 'plugin:$plugin:$id', plugin: plugin, title: id);
    final day = TodayData(date: DateTime(2026), pluginCards: [card('a', '1'), card('b', '1'), card('b', '2'), card('c', '1')]);
    List<String> keys(TodayData d) => [for (final c in d.pluginCards) c.key];
    expect(keys(day.withPluginCards('b', [card('b', '3')])), ['plugin:a:1', 'plugin:b:3', 'plugin:c:1']);
    expect(keys(day.withPluginCards('b', const [])), ['plugin:a:1', 'plugin:c:1']);
    expect(keys(day.withPluginCards('d', [card('d', '1')])).last, 'plugin:d:1');
  });

  for (final (name, size, side) in [
    ('a tablet on the wall, upright', const Size(800, 1280), false),
    ('a tablet lying', const Size(1280, 800), true),
    ('an unfolded phone', const Size(840, 872), true),
    ('a phone', const Size(400, 860), false),
  ]) {
    testWidgets('$name: menu ${side ? 'at the side' : 'at the bottom'}', (tester) async {
      await setScreenSize(tester, size);
      final (_, live) = _hub(_cam(on: false));
      await tester.pumpWidget(_app(live, const MainShell(startPush: false)));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), side ? findsOneWidget : findsNothing);
      expect(find.byType(HubNavBar), side ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
