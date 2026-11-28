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

/// Web only: a tab opened during a tap, filled in later (see the web implementation).
class PendingTab {
  void go(String url) {}
  void close() {}
}

PendingTab openPendingTab() => PendingTab();

/// Web only: opens a tab with its final address during a tap.
void openTab(String url) {}
