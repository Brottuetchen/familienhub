import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../providers/kiosk_provider.dart';

/// Asks before the kiosk is left, with the PIN if one is set. Returns true to leave.
class KioskExitDialog extends ConsumerStatefulWidget {
  const KioskExitDialog({super.key});

  @override
  ConsumerState<KioskExitDialog> createState() => _KioskExitDialogState();
}

class _KioskExitDialogState extends ConsumerState<KioskExitDialog> {
  final _pin = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  void _submit() {
    if (!ref.read(kioskProvider).hasPin) return Navigator.pop(context, true);
    switch (ref.read(kioskProvider.notifier).checkPin(_pin.text)) {
      case PinResult.ok:
        Navigator.pop(context, true);
      case PinResult.wrong:
        _pin.clear();
        setState(() => _error = l10n.kioskPinWrong);
      case PinResult.locked:
        _pin.clear();
        setState(() => _error = l10n.kioskPinLocked(KioskNotifier.pause.inSeconds));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPin = ref.watch(kioskProvider.select((k) => k.hasPin));
    return AlertDialog(
      title: Text(l10n.kioskLeaveQuestion),
      content: hasPin
          ? TextField(
              key: const Key('kiosk-exit-pin'),
              controller: _pin,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(labelText: l10n.kioskPin, errorText: _error),
            )
          : null,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l10n.cancel)),
        FilledButton(key: const Key('kiosk-exit-confirm'), onPressed: _submit, child: Text(l10n.kioskLeave)),
      ],
    );
  }
}
