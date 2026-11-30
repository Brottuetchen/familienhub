import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// What the frame finished loading: its path and the document's content type (null when it cannot be read).
typedef HtmlFrameLoaded = void Function(String path, String? contentType);

/// Lets the owner of an [HtmlFrame] reload it or tell its page that it is being closed.
class HtmlFrameController {
  web.HTMLIFrameElement? _frame;
  String? _pending;

  void load(String url) {
    final f = _frame;
    if (f == null) {
      _pending = url;
    } else {
      f.src = url;
    }
  }

  /// Courtesy for the page (same origin): pause its media and send `familienhub:close`. Removing the iframe from
  /// the page, which happens when the screen goes away, unloads the document and stops everything else.
  void notifyClose() {
    try {
      final doc = _frame?.contentDocument;
      final media = doc?.querySelectorAll('audio,video');
      for (var i = 0; i < (media?.length ?? 0); i++) {
        (media!.item(i) as web.HTMLMediaElement?)?.pause();
      }
      _frame?.contentWindow?.dispatchEvent(web.CustomEvent('familienhub:close'));
    } catch (_) {}
  }
}

/// An iframe showing [url] on the hub's own origin. Plugin pages show here in the web app: the app on the iPhone home
/// screen opens no tab from a tap (`window.open` is dropped, prod 2026-11-30), an iframe needs no permission at all.
class HtmlFrame extends StatelessWidget {
  final String url;
  final HtmlFrameController controller;
  final HtmlFrameLoaded? onLoaded;
  const HtmlFrame({super.key, required this.url, required this.controller, this.onLoaded});

  @override
  Widget build(BuildContext context) {
    return HtmlElementView.fromTagName(
      tagName: 'iframe',
      onElementCreated: (element) {
        final frame = element as web.HTMLIFrameElement;
        frame.style
          ..border = 'none'
          ..width = '100%'
          ..height = '100%'
          ..backgroundColor = 'white'; // like a browser tab: pages without a background of their own stay readable
        frame.allow = 'autoplay; fullscreen';
        frame.addEventListener(
            'load',
            (web.Event _) {
              String path = '';
              String? type;
              try {
                path = frame.contentWindow?.location.pathname ?? '';
                type = frame.contentDocument?.contentType;
              } catch (_) {} // not readable: treat as loaded
              onLoaded?.call(path, type);
            }.toJS);
        controller._frame = frame;
        frame.src = controller._pending ?? url;
        controller._pending = null;
      },
    );
  }
}
