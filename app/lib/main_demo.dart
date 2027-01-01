import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo/demo_backend.dart';
import 'demo/demo_frame.dart';
import 'l10n/l10n.dart';
import 'main.dart';
import 'providers/kiosk_provider.dart';
import 'providers/providers.dart';
import 'services/api_client.dart';
import 'services/session_store.dart';
import 'services/web_platform.dart' as webp;

/// Entry point of the browser demo: the real app on top of an in-memory server with a made-up family.
/// Built by tool/build_demo.sh and published next to the docs. `?lang=de` or `?lang=en` picks the language,
/// `?kiosk=1` starts with the wall tablet view.
Future<void> main() async {
  final query = webp.startQuery();
  final lang = query['lang'];
  // Settings, caches and the queue stay in memory: the demo leaves nothing behind in the visitor's browser.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    if (appLanguages.containsKey(lang)) languagePrefKey: lang!,
    if (query['kiosk'] == '1') KioskNotifier.activeKey: true,
  });
  await prepareApp();
  runApp(const DemoApp());
}

/// The demo from its first screen. "Start over" throws the whole state away, including the family's data.
class DemoApp extends StatefulWidget {
  const DemoApp({super.key});

  @override
  State<DemoApp> createState() => _DemoAppState();
}

class _DemoAppState extends State<DemoApp> {
  int _run = 0;

  @override
  Widget build(BuildContext context) => ProviderScope(
        key: ValueKey(_run),
        overrides: [apiClientProvider.overrideWith((ref) => demoApiClient())],
        child: DemoFrame(
          onRestart: () => setState(() => _run++),
          child: const FamilienhubApp(),
        ),
      );
}

/// Signed in from the start, like after a real login.
ApiClient demoApiClient({DemoBackend? backend}) => ApiClient(
      httpClient: backend ?? DemoBackend(),
      store: MemorySessionStore(url: webp.pageBaseUrl() ?? 'https://demo.invalid', access: 'demo', refresh: 'demo'),
    );
