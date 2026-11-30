import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../../models/plugin_user.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';
import 'plugin_page_frame_screen.dart';
import 'plugin_page_screen.dart';

/// Pages of active plugins for *More*. Errors (older server, offline) leave the list empty.
final pluginPagesProvider = FutureProvider.autoDispose<List<PluginPageInfo>>((ref) async {
  ref.watch(sessionScopeProvider);
  try {
    return await ref.watch(apiClientProvider).pluginPages();
  } catch (_) {
    return const [];
  }
});

/// How a plugin page address is opened; tests replace it.
typedef PageOpener = Future<bool> Function(Uri uri);

final pageOpenerProvider = Provider<PageOpener>((ref) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

/// Whether plugin pages open in the in-app WebView (Android/iOS). The web app frames them instead; tests replace it.
final inAppPluginPagesProvider = Provider<bool>(
    (ref) => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS));

/// Asks the hub for a fresh, short-lived link (the page cannot use the app's login) and shows it in the app: in the
/// WebView on Android/iOS, in an iframe in the web app. Other platforms open it in the browser.
Future<void> openPluginPage(BuildContext context, WidgetRef ref, String plugin, String page, {String path = ''}) async {
  final inApp = ref.read(inAppPluginPagesProvider);
  final framed = !inApp && kIsWeb;
  try {
    final uri = await ref.read(apiClientProvider).pluginPageLink(plugin, page, path: path);
    if (inApp || framed) {
      if (!context.mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => inApp
              ? PluginPageScreen(plugin: plugin, page: page, initialUri: uri)
              : PluginPageFrameScreen(plugin: plugin, page: page, initialUri: uri)));
      return;
    }
    final opened = await ref.read(pageOpenerProvider)(uri);
    if (!opened && context.mounted) showInfo(context, l10n.pluginPageOpenFailed);
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}
