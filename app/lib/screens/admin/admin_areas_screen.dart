import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../models/modules.dart';
import '../../providers/providers.dart';
import '../../widgets/common.dart';

/// Admin: hide areas the family does not use. A switch applies at once and for everyone.
class AdminAreasScreen extends ConsumerStatefulWidget {
  const AdminAreasScreen({super.key});

  @override
  ConsumerState<AdminAreasScreen> createState() => _AdminAreasScreenState();
}

class _AdminAreasScreenState extends ConsumerState<AdminAreasScreen> {
  bool _busy = false;

  static (IconData, String) _describe(String area) => switch (area) {
        'meals' => (Icons.restaurant_outlined, l10n.mealPlan),
        'reminders' => (Icons.notifications_active_outlined, l10n.reminders),
        'birthdays' => (Icons.cake_outlined, l10n.birthdays),
        'timetable' => (Icons.calendar_view_week_outlined, l10n.timetable),
        'stars' => (Icons.star_outline_rounded, l10n.starsTitle),
        _ => (Icons.widgets_outlined, area),
      };

  Future<void> _set(String area, bool shown) async {
    setState(() => _busy = true);
    try {
      final hidden = {...ref.read(appModulesProvider).hidden};
      shown ? hidden.remove(area) : hidden.add(area);
      await ref.read(apiClientProvider).saveHiddenAreas(hidden);
      await ref.read(modulesProvider.notifier).refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final modules = ref.watch(appModulesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.areasTitle)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(l10n.areasExplanation,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          for (final area in AppModules.hideable)
            SwitchListTile(
              key: Key('area-$area'),
              secondary: Icon(_describe(area).$1),
              title: Text(_describe(area).$2),
              value: modules.shows(area),
              onChanged: _busy ? null : (v) => _set(area, v),
            ),
        ],
      ),
    );
  }
}
