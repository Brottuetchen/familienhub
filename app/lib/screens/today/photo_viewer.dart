import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/plugin_card.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';

/// Shows the pictures of a plugin card large: swipe between them, pinch to zoom. They come through the hub, so nobody
/// has to sign in to the photo server. [open] leads there for those who want it; null hides that.
Future<void> showPhotos(BuildContext context, List<PluginCardSlide> photos, int first, {void Function(Uri link)? open}) =>
    Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      fullscreenDialog: true,
      pageBuilder: (_, __, ___) => PhotoViewer(photos: photos, first: first, open: open),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
    ));

class PhotoViewer extends StatefulWidget {
  final List<PluginCardSlide> photos;
  final int first;
  final void Function(Uri link)? open;
  const PhotoViewer({super.key, required this.photos, this.first = 0, this.open});

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final _pages = PageController(initialPage: widget.first);
  late int _page = widget.first;
  bool _zoomed = false; // then a swipe moves the picture, not the page

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photos[_page];
    final link = Uri.tryParse(photo.link ?? '');
    final canOpen = widget.open != null && link != null && link.scheme == 'https' && link.host.isNotEmpty;
    return Theme(
      data: ThemeData.dark(),
      child: Scaffold(
        key: const Key('photo-viewer'),
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              PageView.builder(
                controller: _pages,
                physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                scrollBehavior: anyPointerDrags(context),
                itemCount: widget.photos.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => _LargePhoto(
                  photo: widget.photos[i],
                  zoomed: (on) {
                    if (on != _zoomed) setState(() => _zoomed = on);
                  },
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton.filledTonal(
                  key: const Key('photo-close'),
                  iconSize: 28,
                  tooltip: l10n.close,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
              Positioned(
                left: 16,
                right: 8,
                bottom: 8,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        [photo.caption, photo.secondary].whereType<String>().join(' · '),
                        style: const TextStyle(color: Colors.white, shadows: [Shadow(blurRadius: 6)]),
                      ),
                    ),
                    if (canOpen)
                      IconButton(
                        key: const Key('photo-open'),
                        tooltip: l10n.pluginCardOpenLink(link.host),
                        onPressed: () => widget.open!(link),
                        icon: const Icon(Icons.open_in_new, color: Colors.white),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LargePhoto extends ConsumerStatefulWidget {
  final PluginCardSlide photo;
  final void Function(bool on) zoomed;
  const _LargePhoto({required this.photo, required this.zoomed});

  @override
  ConsumerState<_LargePhoto> createState() => _LargePhotoState();
}

class _LargePhotoState extends ConsumerState<_LargePhoto> {
  late final Future<Uint8List?> _bytes = ref.read(apiClientProvider).pluginImageBytes(widget.photo.image);
  final _view = TransformationController();

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: HubLoader());
          final bytes = snap.data;
          if (bytes == null) return Center(child: Text(l10n.photoUnavailable, style: const TextStyle(color: Colors.white)));
          return InteractiveViewer(
            transformationController: _view,
            maxScale: 4,
            onInteractionEnd: (_) => widget.zoomed(_view.value.getMaxScaleOnAxis() > 1.01),
            child: Image.memory(
              bytes,
              key: const Key('photo-large'),
              fit: BoxFit.contain,
              gaplessPlayback: true,
              semanticLabel: widget.photo.caption,
              errorBuilder: (_, __, ___) => Center(child: Text(l10n.photoUnavailable)),
            ),
          );
        },
      );
}
