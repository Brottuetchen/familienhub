import 'package:flutter/widgets.dart';

/// What the frame finished loading: its path and the document's content type (null when it cannot be read).
typedef HtmlFrameLoaded = void Function(String path, String? contentType);

/// Lets the owner of an [HtmlFrame] reload it or tell its page that it is being closed.
class HtmlFrameController {
  void load(String url) {}
  void notifyClose() {}
}

/// Web only: an iframe showing [url]. Not used on Android/iOS (they have the in-app WebView).
class HtmlFrame extends StatelessWidget {
  final String url;
  final HtmlFrameController controller;
  final HtmlFrameLoaded? onLoaded;
  const HtmlFrame({super.key, required this.url, required this.controller, this.onLoaded});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
