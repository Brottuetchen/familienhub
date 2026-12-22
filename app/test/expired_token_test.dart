import 'dart:async';
import 'dart:convert';

import 'package:familienhub/screens/today/today_screen.dart';
import 'package:familienhub/services/api_client.dart';
import 'package:familienhub/services/api_exceptions.dart';
import 'package:familienhub/services/session_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'cache_first_test.dart' show todayJson;
import 'helpers.dart';

/// A token whose lifetime ends [seconds] from now.
String token(int seconds) {
  final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 + seconds;
  final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': '1', 'exp': exp}))).replaceAll('=', '');
  return 'e30.$payload.signature';
}

/// A hub that accepts only the token it issued last and notes every request.
class Hub {
  Hub(this.store, {this.lifetime = 1800});

  final MemorySessionStore store;
  final int lifetime;
  final calls = <String>[];
  Completer<http.Response>? today;
  bool rejects = false;
  bool offline = false;

  late final api = ApiClient(store: store, httpClient: MockClient(_answer));

  Future<http.Response> _answer(http.Request r) async {
    calls.add(r.url.path);
    if (offline) throw http.ClientException('offline');
    if (r.url.path == '/api/auth/refresh') {
      return rejects
          ? jsonResponse({'detail': 'no'}, status: 401)
          : jsonResponse({'access_token': token(lifetime), 'refresh_token': 'r2'});
    }
    if (rejects) return jsonResponse({'detail': 'expired'}, status: 401);
    if (r.url.path == '/api/auth/me') return jsonResponse(meJson);
    if (r.url.path == '/api/today') return today?.future ?? jsonResponse(todayJson(3));
    return jsonResponse({}, status: 404);
  }
}

/// A hub whose answers are already saved, opened again after the token has expired.
Future<Hub> openedAgain({int lifetime = 1800}) async {
  final store = MemorySessionStore(url: 'https://hub.test', access: token(1800), refresh: 'r');
  await Hub(store).api.today();
  store.access = token(-60);
  return Hub(store, lifetime: lifetime);
}

void main() {
  setUp(setUpTestEnv);

  test('saved data is available again after one short request', () async {
    final hub = await openedAgain();
    expect(await hub.api.cached('today', (j) => j), isNotNull);
    expect(hub.calls, ['/api/auth/refresh']);
  });

  test('requests with an expired token renew it first, once for all', () async {
    final hub = await openedAgain();
    await Future.wait([hub.api.today(), hub.api.me()]);
    expect(hub.calls.first, '/api/auth/refresh');
    expect(hub.calls.skip(1), unorderedEquals(['/api/today', '/api/auth/me'])); // no 401, nothing twice
    await hub.api.today();
    expect(hub.calls.where((p) => p == '/api/auth/refresh'), hasLength(1));
  });

  test('a rejected session ends as before', () async {
    final hub = await openedAgain();
    hub.rejects = true;
    expect(await hub.api.cached('today', (j) => j), isNull);
    await expectLater(hub.api.today(), throwsA(isA<UnauthorizedException>()));
    expect(hub.store.access, isNull);
  });

  test('offline an expired session shows nothing, stays signed in and keeps changes', () async {
    final hub = await openedAgain();
    hub.offline = true;
    expect(await hub.api.cached('today', (j) => j), isNull);
    await expectLater(hub.api.today(), throwsA(isA<UnauthorizedException>()));
    expect(hub.store.refresh, 'r');
    await hub.api.addShoppingItem('Milch');
    expect(hub.api.pending, hasLength(1));
    expect(hub.calls.toSet(), {'/api/auth/refresh'}); // the change itself was never sent
  });

  test('a device with a wrong clock does not renew before every request', () async {
    final hub = await openedAgain(lifetime: -60);
    await hub.api.today();
    await hub.api.today();
    expect(hub.calls, ['/api/auth/refresh', '/api/today', '/api/today']);
  });

  testWidgets('opened after a break: saved content first, new content when it arrives', (tester) async {
    await setScreenSize(tester, const Size(400, 1400));
    final hub = await openedAgain();
    hub.today = Completer();
    await tester.pumpWidget(appWith(hub.api, const TodayScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('3 Artikel offen'), findsOneWidget);
    hub.today!.complete(jsonResponse(todayJson(4)));
    await tester.pumpAndSettle();
    expect(find.text('4 Artikel offen'), findsOneWidget);
  });

  testWidgets('expires while open: content returns once the session is renewed', (tester) async {
    await setScreenSize(tester, const Size(400, 1400));
    final store = MemorySessionStore(url: 'https://hub.test', access: token(10), refresh: 'r');
    final hub = Hub(store);
    await tester.pumpWidget(appWith(hub.api, const TodayScreen()));
    await tester.pumpAndSettle();
    expect(find.text('3 Artikel offen'), findsOneWidget);
    hub.today = Completer(); // new data takes its time
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(find.text('3 Artikel offen'), findsOneWidget);
    expect(hub.calls.where((p) => p == '/api/auth/refresh'), hasLength(1)); // shared by all kept reads
    hub.today!.complete(jsonResponse(todayJson(4)));
    await tester.pumpAndSettle();
    expect(find.text('4 Artikel offen'), findsOneWidget);
  });

  test('renewal is shared by readers that notice the end one after the other', () async {
    final store = MemorySessionStore(url: 'https://hub.test', access: token(10), refresh: 'r');
    final hub = Hub(store);
    final expiry = (await hub.api.accessExpiresAt())!;
    expect(await hub.api.renewAfter(expiry), isTrue);
    expect(await hub.api.renewAfter(expiry), isTrue);
    expect(hub.calls, ['/api/auth/refresh']);
  });
}
