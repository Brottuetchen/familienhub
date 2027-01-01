import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/hub_style.dart';
import '../../l10n/l10n.dart';
import '../../models/calendar_event.dart';
import '../../models/common.dart';
import '../../models/meals.dart';
import '../../models/modules.dart';
import '../../models/task.dart';
import '../../models/today.dart';
import '../../models/today_layout.dart';
import '../../providers/kiosk_provider.dart';
import '../../providers/providers.dart';
import '../../services/screen_control.dart';
import '../../widgets/common.dart';
import '../../widgets/masonry.dart';
import '../../widgets/weather.dart';
import '../calendar/calendar_screen.dart' show calendarColorsProvider, eventColor;
import '../today/house_controls.dart';
import '../today/plugin_card.dart';
import '../today/today_lines.dart';
import '../today/today_widgets.dart';
import 'kiosk_exit_dialog.dart';

/// The family's day on a wall tablet: clock, weather and large cards, without navigation. It refreshes itself and
/// keeps the screen on. A long press on the clock leaves it (with the PIN, if one is set).
///
/// What can be done here is what the signed-in account may do: the server checks every action.
class KioskScreen extends ConsumerStatefulWidget {
  /// Replaced in tests.
  final DateTime Function() now;
  const KioskScreen({super.key, this.now = DateTime.now});

  @override
  ConsumerState<KioskScreen> createState() => _KioskScreenState();
}

class _KioskScreenState extends ConsumerState<KioskScreen> with WidgetsBindingObserver {
  /// Without a touch for this long, the page goes back to its top.
  static const _idleAfter = Duration(minutes: 1);

  /// Arrangement and areas change rarely.
  static const _settingsEvery = 15;

  final _scroll = ScrollController();
  late final ScreenControl _screen = ref.read(screenControlProvider);
  Timer? _minute;
  Timer? _idle;
  int _minutes = 0;
  bool _foreground = true;
  TodayData? _today; // stays visible while the session is being renewed

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _screen.fullscreen(true);
    _screen.keepOn(true).ignore();
    _waitForMinute();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showInfo(context, l10n.kioskLeaveHint);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minute?.cancel();
    _idle?.cancel();
    _scroll.dispose();
    _screen.keepOn(false).ignore();
    _screen.fullscreen(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final back = state == AppLifecycleState.resumed;
    if (back && !_foreground) {
      _screen.fullscreen(true); // Android shows the system bars again after a switch
      setState(() {});
      _refresh();
    }
    _foreground = back;
  }

  /// One timer for the clock and the data, on the full minute.
  void _waitForMinute() {
    _minute = Timer(Duration(seconds: 60 - widget.now().second), () {
      if (!mounted) return;
      setState(() {}); // clock, day change
      _waitForMinute();
      if (_foreground) _refresh();
    });
  }

  void _refresh() {
    final now = widget.now();
    final modules = ref.read(appModulesProvider);
    ref.read(todayProvider.notifier).refresh().ignore();
    if (modules.has('shopping')) ref.read(shoppingProvider.notifier).refresh().ignore();
    if (modules.has('calendar')) ref.read(eventsProvider.notifier).refresh().ignore();
    if (modules.has('tasks')) ref.read(tasksProvider(TaskView.family).notifier).refresh().ignore();
    if (modules.shows('meals')) {
      for (final week in kioskMealWeeks(now)) {
        ref.read(mealsProvider(week).notifier).refresh().ignore();
      }
    }
    if (++_minutes % _settingsEvery == 0) {
      ref.read(modulesProvider.notifier).refresh().ignore();
      ref.read(todayLayoutProvider.notifier).refresh().ignore();
    }
  }

  void _touched() {
    _idle?.cancel();
    _idle = Timer(_idleAfter, () {
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 400), curve: Curves.easeOut).ignore();
    });
  }

  Future<void> _leave() async {
    final leave = await showDialog<bool>(context: context, builder: (_) => const KioskExitDialog());
    if (leave == true && mounted) await ref.read(kioskProvider.notifier).leave();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(todayProvider);
    final result = async.valueOrNull;
    if (result != null) _today = result.data;
    if (async.hasError && result == null) _today = null; // no longer allowed to see it
    final data = _today;
    final scale = ref.watch(kioskProvider.select((k) => k.scale));
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _touched(),
          onPointerUp: (_) => _screen.fullscreen(true), // a browser only allows it during a tap
          child: SafeArea(
            child: _Zoom(
              scale: scale,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _KioskHeader(now: widget.now(), today: data, result: result, onLeave: _leave),
                  Expanded(
                    child: data != null
                        ? _cards(data, online: result != null && !result.offline && result.refreshError == null)
                        : async.hasError
                            ? ErrorView(error: async.error!, onRetry: () => ref.read(todayProvider.notifier).refresh().ignore())
                            : const Center(child: HubLoader()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cards(TodayData data, {required bool online}) {
    final modules = ref.watch(appModulesProvider);
    final layout = ref.watch(todayLayoutProvider).valueOrNull?.data ?? TodayLayout.builtin;
    final cards = _cardMap(data, modules, online: online);
    final shown = [
      for (final c in kioskOrder(layout, [for (final p in data.pluginCards) p.key]))
        if (modules.shows(c) && cards[c] != null) cards[c]!,
    ];
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        key: const Key('kiosk-cards'),
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Masonry(
          columns: kioskColumns(box.maxWidth),
          children: [for (final (i, c) in shown.indexed) SectionAccentScope(index: i, child: c)],
        ),
      ),
    );
  }

  Map<String, Widget> _cardMap(TodayData data, AppModules modules, {required bool online}) {
    final now = widget.now();
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final family = modules.has('tasks') ? ref.watch(tasksProvider(TaskView.family)).valueOrNull?.data : null;
    final tasks = kioskTasks(data.tasks.items, family?.items ?? const [], now);
    return {
      if (modules.has('calendar'))
        'events': SectionCard(
          key: const Key('kiosk-events'),
          icon: Icons.event,
          title: l10n.tabCalendar,
          child: _Events(now: now),
        ),
      if (modules.has('tasks'))
        'tasks': SectionCard(
          key: const Key('kiosk-tasks'),
          icon: Icons.check_circle_outline,
          title: l10n.tabTasks,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!data.tasks.isOk)
              Text(l10n.tasksUnavailable, style: muted)
            else if (tasks.isEmpty)
              Text(l10n.nothingDue, style: muted),
            if (tasks.isNotEmpty) TaskChecklist(tasks: tasks, online: online, limit: _taskLimit),
            if (tasks.length > _taskLimit) Text(l10n.moreCount(tasks.length - _taskLimit), style: muted),
          ]),
        ),
      if (modules.has('shopping'))
        'shopping': SectionCard(
          key: const Key('kiosk-shopping'),
          icon: Icons.shopping_cart,
          title: l10n.shoppingList,
          child: ShoppingQuick(openCount: data.shoppingOpen, online: online, limit: 12),
        ),
      'meals': SectionCard(
        key: const Key('kiosk-meals'),
        icon: Icons.restaurant,
        title: l10n.mealPlan,
        child: _Meals(now: now),
      ),
      // Its own poll is meant for a phone in the hand; a tablet that runs all day asks less often
      'house': HouseCard(online: online, states: data.house, pollEvery: const Duration(seconds: 15)),
      if (data.reminders.isNotEmpty)
        'reminders': SectionCard(
          key: const Key('kiosk-reminders'),
          icon: Icons.notifications_active_outlined,
          title: l10n.reminders,
          child: ReminderLines(data.reminders),
        ),
      if (data.birthdays.isNotEmpty)
        'birthdays': SectionCard(
          key: const Key('kiosk-birthdays'),
          icon: Icons.cake_outlined,
          title: l10n.birthdays,
          child: BirthdayLines(data.birthdays),
        ),
      if (data.timetable.isNotEmpty)
        'timetable': SectionCard(
          key: const Key('kiosk-timetable'),
          icon: Icons.calendar_view_week_outlined,
          title: l10n.timetable,
          child: TimetableLines(data.timetable),
        ),
      for (final c in data.pluginCards) c.key: PluginCard(card: c, opens: false),
    };
  }

  static const _taskLimit = 10;
}

/// How many cards fit side by side.
int kioskColumns(double width) => (width / 320).floor().clamp(1, 4);

/// Order of the cards: as arranged for "Today" by this account or the family, otherwise what a wall is asked first.
List<String> kioskOrder(TodayLayout layout, List<String> pluginCards) {
  const order = ['events', 'tasks', 'shopping', 'meals', 'house', 'reminders', 'birthdays', 'timetable'];
  if (layout.source == 'builtin') return [...order, ...pluginCards];
  return [for (final c in layout.withPluginCards(pluginCards).cards) if (c.visible) c.id];
}

/// Open tasks for the wall: what "Today" lists, plus the family's tasks that are due within a week or have no date.
List<Task> kioskTasks(List<Task> today, List<Task> family, DateTime now) {
  final until = DateTime(now.year, now.month, now.day + 8);
  final seen = <String>{};
  final tasks = [
    for (final t in today) if (!t.done && seen.add(t.identity)) t,
    for (final t in family) if (!t.done && (t.due == null || t.due!.isBefore(until)) && seen.add(t.identity)) t,
  ];
  final order = {for (final (i, t) in tasks.indexed) t.identity: i};
  return tasks
    ..sort((a, b) {
      if (a.due == null || b.due == null) {
        if (a.due != null) return -1;
        if (b.due != null) return 1;
      } else if (a.due!.compareTo(b.due!) case final c when c != 0) {
        return c;
      }
      return order[a.identity]!.compareTo(order[b.identity]!);
    });
}

/// The next events by day. An event of several days is listed once, on its first day in view.
List<(DateTime, List<CalendarEvent>)> kioskEvents(List<CalendarEvent> events, DateTime now, {int days = 7, int limit = 10}) {
  final out = <(DateTime, List<CalendarEvent>)>[];
  final listed = <CalendarEvent>{};
  for (var i = 0; i < days && listed.length < limit; i++) {
    final day = DateTime(now.year, now.month, now.day + i);
    final here = [
      for (final e in events)
        if (!listed.contains(e) && e.occursOn(day) && (e.allDay || e.end == null || e.end!.isAfter(now))) e,
    ]..sort((a, b) => a.allDay != b.allDay ? (a.allDay ? -1 : 1) : a.start!.compareTo(b.start!));
    final fits = here.take(limit - listed.length).toList();
    if (fits.isEmpty) continue;
    listed.addAll(fits);
    out.add((day, fits));
  }
  return out;
}

/// The weeks that hold the next days of the meal plan.
List<String> kioskMealWeeks(DateTime now) =>
    {isoWeekOf(now), isoWeekOf(DateTime(now.year, now.month, now.day + _mealDays - 1))}.toList();

const _mealDays = 4;

class _KioskHeader extends StatelessWidget {
  final DateTime now;
  final TodayData? today;
  final ApiResult<TodayData>? result;
  final VoidCallback onLeave;
  const _KioskHeader({required this.now, required this.today, required this.result, required this.onLeave});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = HubStyle.of(context);
    final weather = today?.weather;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              onLongPressHint: l10n.kioskLeave,
              child: GestureDetector(
                key: const Key('kiosk-clock'),
                behavior: HitTestBehavior.opaque,
                onLongPress: onLeave,
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 20,
                  children: [
                    Text(
                      localDate('HH:mm').format(now),
                      style: theme.textTheme.displayMedium?.copyWith(
                        fontWeight: style.titleWeight,
                        height: 1.1,
                        fontFeatures: const [FontFeature.tabularFigures()], // the digits do not move every minute
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(localDate('EEEE, d. MMMM').format(now), style: theme.textTheme.titleLarge),
                        if (weather != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: WeatherLine(
                              weather: weather,
                              iconSize: 24,
                              style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          ReadStatusIcon(result: result),
        ],
      ),
    );
  }
}

/// Shows [child] enlarged as a whole: text, symbols and touch targets.
class _Zoom extends StatelessWidget {
  final double scale;
  final Widget child;
  const _Zoom({required this.scale, required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest / scale;
          return SizedBox.fromSize(
            size: box.biggest, // without a fixed size the box would shrink to its child instead of enlarging it
            child: FittedBox(
              fit: BoxFit.fill,
              child: SizedBox.fromSize(
                size: size,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(size: size, padding: EdgeInsets.zero, viewInsets: EdgeInsets.zero),
                  child: child,
                ),
              ),
            ),
          );
        },
      );
}

class _Events extends ConsumerWidget {
  final DateTime now;
  const _Events({required this.now});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = ref.watch(calendarColorsProvider);
    final events = ref.watch(eventsProvider).valueOrNull?.data;
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    if (events == null) return Text(l10n.loading, style: muted);
    final days = kioskEvents(events, now);
    if (days.isEmpty) return Text(l10n.kioskNoEvents, style: muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (day, list)) in days.indexed) ...[
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 10, bottom: 2),
            child: Text(dayLabel(day, now: now),
                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
          ),
          for (final e in list)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 4,
                      decoration: BoxDecoration(color: eventColor(context, e, colors), borderRadius: BorderRadius.circular(2)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                        Text(_when(e), style: theme.textTheme.bodySmall?.merge(muted)),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  static String _when(CalendarEvent e) {
    final end = e.end;
    if (e.isMultiDay && end != null) {
      // The end of an all-day event is the day after its last day
      final last = e.allDay ? DateTime(end.year, end.month, end.day - 1) : end;
      return l10n.kioskUntil(localDate('EEE, d. MMM').format(last));
    }
    if (e.allDay) return l10n.allDayLower;
    return end == null ? timeLabel(e.start!) : '${timeLabel(e.start!)} – ${timeLabel(end)}';
  }
}

class _Meals extends ConsumerWidget {
  final DateTime now;
  const _Meals({required this.now});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = {
      for (final week in kioskMealWeeks(now))
        for (final d in ref.watch(mealsProvider(week)).valueOrNull?.data.days ?? const <MealDay>[])
          DateTime(d.date.year, d.date.month, d.date.day): d.entries,
    };
    final theme = Theme.of(context);
    final rows = [
      for (var i = 0; i < _mealDays; i++)
        if (DateTime(now.year, now.month, now.day + i) case final day)
          if (days[day] case final entries? when entries.isNotEmpty) (i, day, entries),
    ];
    if (rows.isEmpty) return Text(l10n.kioskNoMeals, style: TextStyle(color: theme.colorScheme.onSurfaceVariant));
    return Column(
      children: [
        for (final (offset, day, entries) in rows)
          TodayLine(
            leading: offset < 2 ? dayLabel(day, now: now) : localDate('EEEE').format(day),
            text: entries.map((e) => e.title).join(', '),
          ),
      ],
    );
  }
}
