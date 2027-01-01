import 'package:flutter/material.dart';

import '../../models/birthday.dart';
import '../../models/timetable.dart';
import '../../models/today.dart';
import '../../widgets/common.dart';

/// One line of a card: a narrow label, then the text.
class TodayLine extends StatelessWidget {
  final String leading;
  final Color? leadingColor;
  final String text;
  final bool wide; // no leading column: the text takes the whole line
  final bool stacked; // label above the text, for a half-width card
  const TodayLine({super.key, required this.leading, required this.text, this.leadingColor, this.wide = false, this.stacked = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = Text(
      leading,
      style: theme.textTheme.bodySmall?.copyWith(
        color: leadingColor ?? theme.colorScheme.onSurfaceVariant,
      ),
    );
    if (stacked) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [label, Text(text)]),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!wide)
          SizedBox(width: 92, child: label),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class BirthdayLines extends StatelessWidget {
  final List<Birthday> birthdays;
  const BirthdayLines(this.birthdays, {super.key});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final b in birthdays) TodayLine(leading: '', text: b.whenText, wide: true)],
      );
}

class ReminderLines extends StatelessWidget {
  final List<TodayReminder> reminders;
  const ReminderLines(this.reminders, {super.key});

  @override
  Widget build(BuildContext context) => Column(
        children: [for (final r in reminders) TodayLine(leading: r.due == null ? '' : timeLabel(r.due!), text: r.title)],
      );
}

class TimetableLines extends StatelessWidget {
  final List<TodayTimetableChild> children;
  const TimetableLines(this.children, {super.key});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final c in children)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '${c.name}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: c.summary),
              ])),
            ),
        ],
      );
}
