import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../../models/plugin_card.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';
import '../more/plugin_pages.dart';
import 'live_picture.dart';
import 'photo_viewer.dart';

/// A card an installed plugin adds to "Today": title, icon, a few lines, an optional picture and badge, and an
/// optional target: a page of the plugin (inside the app) or a link (outside). The server has already validated and shortened all of it.
/// The picture is a hub path (`/api/plugins/<id>/…`) and is loaded with the login, like other hub images.
class PluginCard extends ConsumerWidget {
  final PluginCardData card;

  /// Opens the link; replaced in tests.
  final Future<void> Function(Uri uri)? openUrl;

  /// False on the kiosk: the card only shows, it leads nowhere.
  final bool opens;
  const PluginCard({super.key, required this.card, this.openUrl, this.opens = true});

  Uri? get _link => opens ? _httpsUri(card.link) : null;

  Future<void> _open(Uri uri) =>
      opens ? (openUrl ?? (u) => launchUrl(u, mode: LaunchMode.externalApplication))(uri) : Future<void>.value();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final page = opens ? card.page : null;
    final link = page == null ? _link : null;
    final slides = card.slides.length >= 2 ? card.slides : const <PluginCardSlide>[];
    final image = slides.isEmpty ? card.image : null;
    // Pictures open large in the app. The link to the photo server stays on its own line: there one has to sign in.
    final photos = [
      if (image != null && !card.live) PluginCardSlide(image, caption: card.title, link: card.link) else ...slides,
    ];
    void large(int first) => showPhotos(context, photos, first, open: opens ? (uri) => _open(uri) : null).ignore();
    return SectionCard(
      key: Key('plugin-card-${card.key}'),
      icon: pluginCardIcon(card.icon),
      title: card.title,
      onTap: page != null
          ? () => openPluginPage(context, ref, card.plugin, page.id, path: page.path)
          : photos.isNotEmpty
              ? () => large(0)
              : (link == null ? null : () => _open(link)),
      trailing: card.switchOn != null
          ? _CardSwitch(card: card)
          : card.badge == null
          ? (page != null
              ? Icon(Icons.chevron_right, size: 20, color: theme.colorScheme.onSurfaceVariant)
              : (link == null || photos.isNotEmpty ? null : Icon(Icons.open_in_new, size: 18, color: theme.colorScheme.onSurfaceVariant)))
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 96),
              child: Container(
                key: Key('plugin-card-badge-${card.key}'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  card.badge!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                ),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (card.live)
            Padding(
              padding: EdgeInsets.only(bottom: card.lines.isEmpty ? 0 : 8),
              child: LivePicture(plugin: card.plugin, card: card.id, label: card.title),
            )
          else if (slides.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: card.lines.isEmpty ? 0 : 8),
              child: _PluginCardSlides(slides: slides, label: card.title, open: large),
            ),
          if (image != null && !card.live)
            Padding(
              padding: EdgeInsets.only(bottom: card.lines.isEmpty ? 0 : 8),
              child: _PluginCardImage(path: image, label: card.title),
            ),
          for (final line in card.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.text),
                  if (line.secondary != null) Text(line.secondary!, style: muted),
                ],
              ),
            ),
          if (card.lines.isEmpty && image == null && slides.isEmpty && !card.live) Text(l10n.pluginCardEmpty, style: muted),
          if (link != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: photos.isEmpty
                  ? Text(l10n.pluginCardOpenLink(link.host), style: muted)
                  : InkWell(
                      key: const Key('plugin-card-link'),
                      onTap: () => _open(link),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(l10n.pluginCardOpenLink(link.host), style: muted),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

/// The switch in a card's title. It shows the wanted position at once and the plugin's answer afterwards.
class _CardSwitch extends ConsumerStatefulWidget {
  final PluginCardData card;
  const _CardSwitch({required this.card});

  @override
  ConsumerState<_CardSwitch> createState() => _CardSwitchState();
}

class _CardSwitchState extends ConsumerState<_CardSwitch> {
  bool? _wanted; // on its way

  Future<void> _move(bool on) async {
    final card = widget.card;
    if (!on && card.confirmOff != null) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(card.title),
          content: Text(card.confirmOff!),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
            FilledButton(
              key: const Key('card-switch-off'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.cardSwitchOff),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() => _wanted = on);
    try {
      final cards = await ref.read(apiClientProvider).switchPluginCard(card.plugin, card.id, on);
      if (mounted) ref.read(todayProvider.notifier).patch((t) => t.withPluginCards(card.plugin, cards));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _wanted = null);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.card.title,
        child: Switch(
          key: Key('card-switch-${widget.card.key}'),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          value: _wanted ?? widget.card.switchOn!,
          onChanged: _wanted == null ? _move : null,
        ),
      );
}

Uri? _httpsUri(String? value) {
  final uri = Uri.tryParse(value ?? '');
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty ? uri : null;
}

/// Two or more pictures in one card: swipe between them, dots show where you are. Tapping a picture shows it large.
class _PluginCardSlides extends StatefulWidget {
  final List<PluginCardSlide> slides;
  final String label;
  final void Function(int index) open;
  const _PluginCardSlides({required this.slides, required this.label, required this.open});

  @override
  State<_PluginCardSlides> createState() => _PluginCardSlidesState();
}

class _PluginCardSlidesState extends State<_PluginCardSlides> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final slides = widget.slides;
    final current = slides[_page.clamp(0, slides.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PictureFrame(
          child: PageView.builder(
            key: const Key('plugin-card-slides'),
            controller: _controller,
            scrollBehavior: anyPointerDrags(context),
            itemCount: slides.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: GestureDetector(
                onTap: () => widget.open(i),
                child: _PluginCardImage(path: slides[i].image, label: slides[i].caption ?? widget.label),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (current.caption != null) Text(current.caption!, key: const Key('plugin-card-slide-caption')),
                  if (current.secondary != null) Text(current.secondary!, style: muted),
                ],
              ),
            ),
            for (var i = 0; i < slides.length; i++)
              Container(
                key: Key('plugin-card-slide-dot-$i'),
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(left: 4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _page ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The place for a picture: a square as wide as the card, on wide cards at most 360 high. The same for every
/// picture, so the card keeps its height while swiping.
class _PictureFrame extends StatelessWidget {
  final Widget child;
  const _PictureFrame({required this.child});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360, minWidth: double.infinity),
        child: AspectRatio(aspectRatio: 1, child: child),
      );
}

class _PluginCardImage extends ConsumerStatefulWidget {
  final String path;
  final String label;
  const _PluginCardImage({required this.path, required this.label});

  @override
  ConsumerState<_PluginCardImage> createState() => _PluginCardImageState();
}

class _PluginCardImageState extends ConsumerState<_PluginCardImage> {
  late Future<Uint8List?> _bytes = ref.read(apiClientProvider).pluginImageBytes(widget.path);

  @override
  void didUpdateWidget(_PluginCardImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _bytes = ref.read(apiClientProvider).pluginImageBytes(widget.path);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) return const SizedBox.shrink(); // loading, offline or not an image: no picture
        // The whole picture, never cropped. What is left of the frame shows the same picture, blurred.
        return _PictureFrame(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16, tileMode: TileMode.clamp),
                  child: Image.memory(
                    bytes,
                    cacheWidth: 48, // blurred anyway, so decode it small
                    fit: BoxFit.cover,
                    color: Colors.black38,
                    colorBlendMode: BlendMode.darken,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
                Image.memory(
                  bytes,
                  key: const Key('plugin-card-image'),
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  semanticLabel: widget.label,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
