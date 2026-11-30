import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../providers/providers.dart';
import '../../widgets/html_frame.dart';
import 'plugin_page_nav.dart';

/// Web: a plugin page in a full-screen iframe inside the app, the web counterpart of [PluginPageScreen].
///
/// The app on the iPhone home screen silently drops `window.open`, so a new tab is no option there (prod 2026-11-30);
/// the hub lets its own origin frame plugin pages. When the signed link has expired, the hub answers with a JSON
/// error instead of the page: a fresh link is fetched once and the current sub-path is reloaded.
class PluginPageFrameScreen extends ConsumerStatefulWidget {
  final String plugin;
  final String page;
  final Uri initialUri;
  const PluginPageFrameScreen({super.key, required this.plugin, required this.page, required this.initialUri});

  @override
  ConsumerState<PluginPageFrameScreen> createState() => _PluginPageFrameScreenState();
}

class _PluginPageFrameScreenState extends ConsumerState<PluginPageFrameScreen> {
  final _frame = HtmlFrameController();
  late Uri _link = widget.initialUri;
  bool _loading = true;
  bool _retried = false;
  bool _failed = false;
  String _path = ''; // the frame's last path, kept for a refreshed link

  void _onLoaded(String path, String? contentType) {
    if (!mounted) return;
    if (path.isNotEmpty) _path = path;
    final isError = contentType != null && contentType.contains('json');
    if (!isError) {
      setState(() {
        _loading = false;
        _failed = false;
      });
      _retried = false;
      return;
    }
    unawaited(_refreshLink());
  }

  /// The hub refused the link (expired): ask for a fresh one once and keep the sub-path.
  Future<void> _refreshLink() async {
    if (_retried) {
      setState(() => _failed = true);
      return;
    }
    _retried = true;
    try {
      final sub = pluginPageSubPath(_link.replace(path: _path), _link);
      final fresh = await ref.read(apiClientProvider).pluginPageLink(widget.plugin, widget.page, path: sub);
      if (!mounted) return;
      _link = fresh;
      setState(() {
        _failed = false;
        _loading = true;
      });
      _frame.load(fresh.toString());
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _close() {
    _frame.notifyClose();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          Positioned.fill(child: HtmlFrame(url: _link.toString(), controller: _frame, onLoaded: _onLoaded)),
          if (_loading && !_failed)
            const Positioned.fill(
              child: ColoredBox(
                  color: Colors.black, child: Center(child: CircularProgressIndicator(key: Key('plugin-page-loading')))),
            ),
          if (_failed)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(l10n.pluginPageLoadFailed, style: const TextStyle(color: Colors.white)),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('plugin-page-retry'),
                      onPressed: () {
                        _retried = false;
                        unawaited(_refreshLink());
                      },
                      child: Text(l10n.pluginPageRetry),
                    ),
                  ]),
                ),
              ),
            ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: IconButton.filled(
                  key: const Key('plugin-page-close'),
                  tooltip: l10n.pluginPageClose,
                  style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                  icon: const Icon(Icons.close),
                  onPressed: _close,
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
