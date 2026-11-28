import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../../models/plugin_user.dart';
import '../../providers/providers.dart';
import '../../services/web_platform.dart' as webp;
import '../../widgets/common.dart';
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

/// Whether plugin pages open in the in-app WebView (Android/iOS). The web client opens a new tab; tests replace it.
final inAppPluginPagesProvider = Provider<bool>(
    (ref) => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS));

/// Web: signed page links fetched ahead of the tap. The app on the iPhone home screen only opens a tab whose address
/// is known inside the tap; a blank tab pointed at the link afterwards stays blank (prod 2026-11-28). Links live
/// 15 minutes on the hub, here they count as fresh for 10, so an opened page has time left for its requests.
class PluginPageLinks {
  PluginPageLinks({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  final _links = <String, (Uri, DateTime)>{};
  static const maxAge = Duration(minutes: 10);

  /// Stores [link], the address of the page's start (fetched with an empty path).
  void put(String plugin, String page, Uri link) => _links['$plugin/$page'] = (link, _now());

  /// A fresh link to [path] below the page, or null.
  Uri? fresh(String plugin, String page, {String path = ''}) {
    final hit = _links['$plugin/$page'];
    if (hit == null || _now().difference(hit.$2) >= maxAge) return null;
    final rest = path.split('/').where((s) => s.isNotEmpty).map(Uri.encodeComponent).join('/');
    return rest.isEmpty ? hit.$1 : hit.$1.replace(path: '${hit.$1.path}$rest');
  }
}

final pluginPageLinksProvider = Provider<PluginPageLinks>((ref) {
  ref.watch(sessionScopeProvider);
  return PluginPageLinks();
});

/// Web: fetches the links of all pages that have none fresh (app start, back in the foreground, *More*).
Future<void> warmPluginPageLinks(WidgetRef ref) async {
  if (!kIsWeb || ref.read(inAppPluginPagesProvider)) return;
  final links = ref.read(pluginPageLinksProvider);
  final api = ref.read(apiClientProvider);
  try {
    for (final p in await api.pluginPages()) {
      if (links.fresh(p.plugin, p.id) == null) links.put(p.plugin, p.id, await api.pluginPageLink(p.plugin, p.id));
    }
  } catch (_) {} // offline or older hub: the tap fetches its link itself
}

/// Asks the hub for a fresh, short-lived link (the page cannot use the app's login) and opens it in the in-app
/// WebView, or in the browser on the web.
Future<void> openPluginPage(BuildContext context, WidgetRef ref, String plugin, String page, {String path = ''}) async {
  final inApp = ref.read(inAppPluginPagesProvider);
  final web = !inApp && kIsWeb;
  if (web) {
    final ready = ref.read(pluginPageLinksProvider).fresh(plugin, page, path: path);
    if (ready != null) {
      webp.openTab(ready.toString());
      return;
    }
  }
  // Web without a link at hand: a browser opens the tab before the first await, while the tap still counts as a user
  // action (Safari). The home-screen app cannot fill such a tab later: it fetches the link and offers a second tap.
  final standalone = web && webp.isStandalone();
  final tab = web && !standalone ? webp.openPendingTab() : null;
  try {
    final uri = await ref.read(apiClientProvider).pluginPageLink(plugin, page, path: path);
    if (tab != null) {
      tab.go(uri.toString());
      return;
    }
    if (standalone) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(l10n.pluginPageReady),
          duration: const Duration(seconds: 10),
          action: SnackBarAction(label: l10n.pluginPageOpen, onPressed: () => webp.openTab(uri.toString())),
        ));
      unawaited(warmPluginPageLinks(ref));
      return;
    }
    if (inApp) {
      if (!context.mounted) return;
      await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => PluginPageScreen(plugin: plugin, page: page, initialUri: uri)));
      return;
    }
    final opened = await ref.read(pageOpenerProvider)(uri);
    if (!opened && context.mounted) showInfo(context, l10n.pluginPageOpenFailed);
  } catch (e) {
    tab?.close();
    if (context.mounted) showError(context, e);
  }
}
