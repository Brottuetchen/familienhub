import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kiosk mode of this device: a wall tablet that only shows the family's day.
@immutable
class KioskState {
  /// The saved settings are read. Until then it is open whether the app or the kiosk is shown.
  final bool loaded;
  final bool active;

  /// Zoom of the kiosk page (1.0 = like the app).
  final double scale;

  /// "salt:hash" of the PIN that leaves the kiosk, or null.
  final String? pin;

  const KioskState({this.loaded = false, this.active = false, this.scale = defaultScale, this.pin});

  static const defaultScale = 1.25;
  static const scales = [1.0, 1.25, 1.5, 2.0];

  bool get hasPin => pin != null;

  KioskState copyWith({bool? active, double? scale}) =>
      KioskState(loaded: true, active: active ?? this.active, scale: scale ?? this.scale, pin: pin);

  KioskState withPin(String? value) => KioskState(loaded: true, active: active, scale: scale, pin: value);
}

/// What came of an attempt to leave with a PIN.
enum PinResult { ok, wrong, locked }

/// Saved per device. The PIN keeps children and guests from leaving the page by accident; what the tablet may do is
/// decided by the role of the signed-in account on the server, never by this PIN.
class KioskNotifier extends StateNotifier<KioskState> {
  final DateTime Function() now;
  KioskNotifier({this.now = DateTime.now}) : super(const KioskState()) {
    _load();
  }

  static const activeKey = 'kiosk_active';
  static const _scaleKey = 'kiosk_scale';
  static const _pinKey = 'kiosk_pin';

  /// After this many wrong PINs there is a pause.
  static const maxAttempts = 5;
  static const pause = Duration(seconds: 30);
  int _wrong = 0;
  DateTime? _lockedUntil;

  static bool validPin(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);

  Future<void> _load() async {
    var loaded = const KioskState(loaded: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final scale = prefs.getDouble(_scaleKey);
      loaded = KioskState(
        loaded: true,
        active: prefs.getBool(activeKey) ?? false,
        scale: KioskState.scales.contains(scale) ? scale! : KioskState.defaultScale,
        pin: prefs.getString(_pinKey),
      );
    } catch (_) {
      // unreadable settings: the normal app
    }
    if (mounted) state = loaded;
  }

  Future<void> start() => _setActive(true);

  Future<void> leave() => _setActive(false);

  Future<void> _setActive(bool active) async {
    state = state.copyWith(active: active);
    await (await SharedPreferences.getInstance()).setBool(activeKey, active);
  }

  Future<void> setScale(double scale) async {
    state = state.copyWith(scale: scale);
    await (await SharedPreferences.getInstance()).setDouble(_scaleKey, scale);
  }

  /// Sets a PIN of 4 to 8 digits, or removes it with null.
  Future<void> setPin(String? pin) async {
    final prefs = await SharedPreferences.getInstance();
    if (pin == null) {
      state = state.withPin(null);
      await prefs.remove(_pinKey);
      return;
    }
    if (!validPin(pin)) throw ArgumentError('PIN needs 4 to 8 digits');
    final random = Random.secure();
    final salt = base64Url.encode([for (var i = 0; i < 16; i++) random.nextInt(256)]);
    final saved = '$salt:${_hash(salt, pin)}';
    state = state.withPin(saved);
    await prefs.setString(_pinKey, saved);
  }

  PinResult checkPin(String pin) {
    final until = _lockedUntil;
    if (until != null && now().isBefore(until)) return PinResult.locked;
    final parts = (state.pin ?? '').split(':');
    if (parts.length == 2 && _hash(parts[0], pin) == parts[1]) {
      _wrong = 0;
      _lockedUntil = null;
      return PinResult.ok;
    }
    if (++_wrong < maxAttempts) return PinResult.wrong;
    _wrong = 0;
    _lockedUntil = now().add(pause);
    return PinResult.locked;
  }

  static String _hash(String salt, String pin) => sha256.convert(utf8.encode('$salt:$pin')).toString();
}

final kioskProvider = StateNotifierProvider<KioskNotifier, KioskState>((ref) => KioskNotifier());
