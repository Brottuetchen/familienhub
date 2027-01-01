/// Nicht-Web: keine Browser-Funktionen.
bool get webPushSupported => false;

/// 'granted', 'denied', 'default' oder null, wenn nicht unterstützt.
String? webPushPermission() => null;

/// Läuft als installierte App (Home-Bildschirm)? Auf iOS Voraussetzung für Web Push.
bool isStandalone() => false;

Future<Map<String, dynamic>?> subscribeWebPush(String vapidPublicKey, {bool prompt = true}) async => null;

Stream<String> serviceWorkerRoutes() => const Stream.empty();

/// Query-Parameter der Startadresse (z. B. `oidc_code`, `route`).
Map<String, String> startQuery() => const {};

/// Entfernt Query-Parameter aus der Adresszeile, ohne neu zu laden.
void clearStartQuery() {}

/// Server address of the web app incl. a sub-path prefix, e.g. `https://hub.example.org` (web only).
String? pageBaseUrl() => null;

/// Can the page keep the screen on (Screen Wake Lock)?
bool get wakeLockSupported => false;

Future<void> keepScreenOn(bool on) async {}

/// Full screen of the page; the browser only allows it during a tap or key press.
void setFullscreen(bool on) {}
