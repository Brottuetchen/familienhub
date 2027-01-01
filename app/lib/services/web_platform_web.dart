import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'page_base_url.dart';

@JS('JSON.stringify')
external JSString _stringify(JSAny? value);

bool get webPushSupported =>
    web.window.has('PushManager') && web.window.navigator.has('serviceWorker') && web.window.has('Notification');

String? webPushPermission() => web.window.has('Notification') ? web.Notification.permission : null;

bool isStandalone() {
  if (web.window.matchMedia('(display-mode: standalone)').matches) return true;
  // iOS Safari: navigator.standalone
  final standalone = web.window.navigator.getProperty<JSAny?>('standalone'.toJS);
  return standalone != null && standalone.isA<JSBoolean>() && (standalone as JSBoolean).toDart;
}

Uint8List _base64UrlDecode(String input) {
  var s = input.replaceAll('-', '+').replaceAll('_', '/');
  while (s.length % 4 != 0) {
    s += '=';
  }
  return base64Decode(s);
}

/// Fragt (bei [prompt]) die Erlaubnis ab, registriert `push-sw.js` (relativ zur Basis-URL der Seite) und liefert das Abo als JSON.
/// Muss bei [prompt] direkt aus einem Tipp heraus aufgerufen werden (iOS verlangt eine Nutzeraktion).
Future<Map<String, dynamic>?> subscribeWebPush(String vapidPublicKey, {bool prompt = true}) async {
  if (!webPushSupported) return null;
  var permission = web.Notification.permission;
  if (permission != 'granted') {
    if (!prompt) return null;
    permission = (await web.Notification.requestPermission().toDart).toDart;
    if (permission != 'granted') return null;
  }
  final container = web.window.navigator.serviceWorker;
  await container.register('push-sw.js'.toJS).toDart;
  final reg = await container.ready.toDart;
  var sub = await reg.pushManager.getSubscription().toDart;
  sub ??= await reg.pushManager
      .subscribe(web.PushSubscriptionOptionsInit(
        userVisibleOnly: true,
        applicationServerKey: _base64UrlDecode(vapidPublicKey).toJS,
      ))
      .toDart;
  return jsonDecode(_stringify(sub.toJSON()).toDart) as Map<String, dynamic>;
}

/// Ziele aus angetippten Mitteilungen, die der Service Worker an die offene Seite meldet.
Stream<String> serviceWorkerRoutes() {
  if (!web.window.navigator.has('serviceWorker')) return const Stream.empty();
  final controller = StreamController<String>.broadcast();
  web.window.navigator.serviceWorker.addEventListener(
    'message',
    ((web.MessageEvent event) {
      final data = event.data.dartify();
      if (data is Map && data['route'] is String) controller.add(data['route'] as String);
    }).toJS,
  );
  return controller.stream;
}

Map<String, String> startQuery() => Uri.base.queryParameters;

void clearStartQuery() {
  final uri = Uri.base;
  if (uri.query.isEmpty) return;
  final rest = uri.hasFragment ? '${uri.path}#${uri.fragment}' : uri.path;
  // Keep the entry's state: Flutter stores its own there and needs it for the browser's back button.
  web.window.history.replaceState(web.window.history.state, '', rest);
}

/// Server address of the web app: the page's base URL, which includes the Home Assistant ingress prefix.
String? pageBaseUrl() => serverBaseFromPage(web.document.baseURI);

/// Browsers offer the Screen Wake Lock only on secure pages (HTTPS or localhost).
bool get wakeLockSupported => web.window.navigator.has('wakeLock');

web.WakeLockSentinel? _wakeLock;
bool _keepOn = false;
bool _watchingVisibility = false;

/// The browser gives the lock back whenever the page is hidden, so it is requested again when it returns.
Future<void> keepScreenOn(bool on) async {
  _keepOn = on;
  if (!wakeLockSupported) return;
  if (!on) {
    final lock = _wakeLock;
    _wakeLock = null;
    if (lock != null) await lock.release().toDart;
    return;
  }
  if (!_watchingVisibility) {
    _watchingVisibility = true;
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (_keepOn) _requestWakeLock().ignore();
      }).toJS,
    );
  }
  await _requestWakeLock();
}

Future<void> _requestWakeLock() async {
  if (web.document.visibilityState != 'visible') return;
  final current = _wakeLock;
  if (current != null && !current.released) return;
  try {
    final lock = await web.window.navigator.wakeLock.request('screen').toDart;
    if (_keepOn) {
      _wakeLock = lock;
    } else {
      await lock.release().toDart; // left the kiosk in the meantime
    }
  } catch (_) {
    // refused, e.g. battery saver: the device's own display setting applies
  }
}

void setFullscreen(bool on) {
  final active = web.document.fullscreenElement != null;
  if (on == active || (on && isStandalone())) return;
  try {
    if (on) {
      web.document.documentElement?.requestFullscreen().toDart.ignore();
    } else {
      web.document.exitFullscreen().toDart.ignore();
    }
  } catch (_) {
    // not offered (iPhone): the page stays as it is
  }
}
