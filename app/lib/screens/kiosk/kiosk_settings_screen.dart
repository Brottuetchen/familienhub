import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../providers/kiosk_provider.dart';
import '../../providers/providers.dart';
import '../../services/screen_control.dart';
import '../../widgets/common.dart';

/// Size, PIN and start of the kiosk mode on this device.
class KioskSettingsScreen extends ConsumerStatefulWidget {
  const KioskSettingsScreen({super.key});

  @override
  ConsumerState<KioskSettingsScreen> createState() => _KioskSettingsScreenState();
}

class _KioskSettingsScreenState extends ConsumerState<KioskSettingsScreen> {
  final _pin = TextEditingController();
  String? _pinError;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final kiosk = ref.read(kioskProvider.notifier);
    final pin = _pin.text;
    if (pin.isNotEmpty && !KioskNotifier.validPin(pin)) {
      setState(() => _pinError = l10n.kioskPinRule);
      return;
    }
    ref.read(screenControlProvider).fullscreen(true); // the browser wants this directly from the tap
    final navigator = Navigator.of(context);
    if (pin.isNotEmpty) await kiosk.setPin(pin);
    navigator.popUntil((route) => route.isFirst); // the kiosk replaces the app below these pages
    await kiosk.start();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(kioskProvider);
    final user = ref.watch(sessionProvider).user;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.kioskMode)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(l10n.kioskAbout),
          const SizedBox(height: 16),
          if (user != null && user.roleLevel > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SectionCard(
                key: const Key('kiosk-account-hint'),
                icon: Icons.person_outline,
                title: l10n.kioskAccountTitle(user.displayName),
                child: Text(l10n.kioskAccountHint),
              ),
            ),
          Text(l10n.kioskSize, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in KioskState.scales)
                ChoiceChip(
                  key: Key('kiosk-scale-$s'),
                  label: Text('${(s * 100).round()} %'),
                  selected: state.scale == s,
                  onSelected: (_) => ref.read(kioskProvider.notifier).setScale(s),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(l10n.kioskPinTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (state.hasPin)
            Row(
              children: [
                Expanded(child: Text(l10n.kioskPinSet, style: muted)),
                TextButton(
                  key: const Key('kiosk-pin-remove'),
                  onPressed: () => ref.read(kioskProvider.notifier).setPin(null),
                  child: Text(l10n.remove),
                ),
              ],
            )
          else
            TextField(
              key: const Key('kiosk-pin'),
              controller: _pin,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
              onChanged: (_) {
                if (_pinError != null) setState(() => _pinError = null);
              },
              decoration: InputDecoration(
                labelText: l10n.kioskPin,
                helperText: l10n.kioskPinHint,
                helperMaxLines: 3,
                errorText: _pinError,
              ),
            ),
          if (!ref.watch(screenControlProvider).canKeepOn) ...[
            const SizedBox(height: 20),
            Text(l10n.kioskNoWakeLock, key: const Key('kiosk-no-wake-lock'), style: muted),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('kiosk-start'),
            onPressed: _start,
            icon: const Icon(Icons.tablet_android),
            label: Text(l10n.kioskStart),
          ),
          const SizedBox(height: 8),
          Text(l10n.kioskLeaveHint, style: muted, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
