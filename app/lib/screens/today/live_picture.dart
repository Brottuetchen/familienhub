import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';

/// The moving picture of a plugin card (a camera). It runs only while it can be seen and connects again by itself.
///
/// "LIVE" stands there only while pictures really arrive: on a baby monitor a frozen picture must not look alive.
class LivePicture extends ConsumerStatefulWidget {
  final String plugin;
  final String card;
  final String label;
  const LivePicture({super.key, required this.plugin, required this.card, required this.label});

  /// Without a new picture for this long the connection counts as broken. The first one may take longer: a camera
  /// that was asleep starts its stream only now.
  static const stale = Duration(seconds: 6);
  static const firstPicture = Duration(seconds: 20);
  static const retryAfter = Duration(seconds: 3);

  @override
  ConsumerState<LivePicture> createState() => _LivePictureState();
}

class _LivePictureState extends ConsumerState<LivePicture> with WidgetsBindingObserver {
  StreamSubscription<Uint8List>? _frames;
  Timer? _watchdog;
  Timer? _retry;
  ui.Image? _image;
  Uint8List? _next; // the newest picture that arrived while another one was being decoded
  bool _decoding = false;
  bool _live = false;
  bool _failed = false;
  bool _foreground = true;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled; // false below another page
    _update();
  }

  @override
  void didUpdateWidget(LivePicture old) {
    super.didUpdateWidget(old);
    if (old.plugin != widget.plugin || old.card != widget.card) {
      _stop();
      _update();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _update();
  }

  void _update() {
    if (_visible && _foreground) {
      if (_frames == null && _retry == null) _start();
    } else {
      _stop();
    }
  }

  void _start() {
    _watch(LivePicture.firstPicture);
    _frames = ref.read(apiClientProvider).pluginCardLive(widget.plugin, widget.card).listen(
          _arrived,
          onError: (Object _) => _broken(),
          onDone: _broken,
          cancelOnError: true,
        );
  }

  void _stop() {
    _frames?.cancel().ignore();
    _frames = null;
    _watchdog?.cancel();
    _retry?.cancel();
    _retry = null;
    _next = null;
    _live = false;
  }

  void _watch(Duration patience) {
    _watchdog?.cancel();
    _watchdog = Timer(patience, _broken);
  }

  void _broken() {
    if (!mounted) return;
    _stop();
    setState(() => _failed = true);
    _retry = Timer(LivePicture.retryAfter, () {
      _retry = null;
      if (mounted) _update();
    });
  }

  void _arrived(Uint8List jpeg) {
    _watch(LivePicture.stale);
    _next = jpeg;
    if (!_decoding) _decode().ignore();
  }

  /// One picture after the other; on a slow device the ones in between are skipped.
  Future<void> _decode() async {
    _decoding = true;
    try {
      while (_next != null && mounted) {
        final bytes = _next!;
        _next = null;
        final ui.Image image;
        try {
          final codec = await ui.instantiateImageCodec(bytes);
          image = (await codec.getNextFrame()).image;
          codec.dispose();
        } catch (_) {
          continue; // a damaged picture: wait for the next one
        }
        if (!mounted || _frames == null) {
          image.dispose();
          return;
        }
        final old = _image;
        setState(() {
          _image = image;
          _live = true;
          _failed = false;
        });
        old?.dispose();
      }
    } finally {
      _decoding = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: image == null ? 16 / 9 : image.width / image.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            if (image != null)
              Opacity(
                opacity: _live ? 1 : 0.35,
                child: Semantics(
                  image: true,
                  label: widget.label,
                  child: RawImage(key: const Key('live-picture'), image: image, fit: BoxFit.contain),
                ),
              ),
            if (_live)
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  key: const Key('live-mark'),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xFFD62828), borderRadius: BorderRadius.circular(6)),
                  child: const Text('LIVE',
                      style: TextStyle(color: Colors.white, fontSize: 13, height: 1.2, fontWeight: FontWeight.w700)),
                ),
              )
            else if (_failed)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(l10n.livePictureLost,
                      key: const Key('live-lost'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ),
              )
            else
              const Center(child: HubLoader()),
          ],
        ),
      ),
    );
  }
}
