import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';

/// Keeps "Today" up to date while it stays open, for example on a display in the kitchen: everything every few
/// minutes and on a new day, cards with a `refresh` of their own more often. It rests while the page cannot be seen.
class TodayAutoRefresh extends ConsumerStatefulWidget {
  final Widget child;
  const TodayAutoRefresh({super.key, required this.child});

  static const everything = Duration(minutes: 5);

  @override
  ConsumerState<TodayAutoRefresh> createState() => _TodayAutoRefreshState();
}

class _TodayAutoRefreshState extends ConsumerState<TodayAutoRefresh> with WidgetsBindingObserver {
  static const _step = Duration(seconds: 5);
  Timer? _timer;
  Duration _clock = Duration.zero; // counted, so a changed system time does not matter
  Duration _readAll = Duration.zero;
  int _day = DateTime.now().day;
  final _read = <String, Duration>{};
  final _busy = <String>{};
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(_step, (_) => _tick());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _foreground = state == AppLifecycleState.resumed;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    _clock += _step;
    if (!mounted || !_foreground || !TickerMode.valuesOf(context).enabled) return;
    final day = DateTime.now().day;
    if (day != _day || _clock - _readAll >= TodayAutoRefresh.everything) {
      _day = day;
      _readAll = _clock;
      ref.read(todayProvider.notifier).refresh().ignore();
      if (ref.read(appModulesProvider).has('shopping')) ref.read(shoppingProvider.notifier).refresh().ignore();
      return;
    }
    for (final c in ref.read(todayProvider).valueOrNull?.data.pluginCards ?? const []) {
      final every = c.refresh;
      if (every != null && _clock - (_read[c.plugin] ?? Duration.zero) >= every) _readCards(c.plugin).ignore();
    }
  }

  Future<void> _readCards(String plugin) async {
    if (!_busy.add(plugin)) return;
    _read[plugin] = _clock;
    try {
      final cards = await ref.read(apiClientProvider).pluginCards(plugin);
      if (mounted) ref.read(todayProvider.notifier).patch((t) => t.withPluginCards(plugin, cards));
    } catch (_) {
      // the next round tries again; the card keeps what it shows
    } finally {
      _busy.remove(plugin);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
