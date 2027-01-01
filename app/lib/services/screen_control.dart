import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'web_platform.dart' as webp;

/// Screen of the kiosk: keep it on and use all of it. Replaced in tests.
class ScreenControl {
  const ScreenControl();

  static const _channel = MethodChannel('familienhub/screen');

  /// Whether this device lets the app keep the screen on. Browsers only do so over HTTPS.
  bool get canKeepOn => !kIsWeb || webp.wakeLockSupported;

  Future<void> keepOn(bool on) async {
    if (kIsWeb) return webp.keepScreenOn(on);
    try {
      await _channel.invokeMethod<void>('keepOn', on);
    } catch (_) {
      // no support on this platform: the device's own display setting applies
    }
  }

  /// Hides the system bars. In the browser this only works during a tap or key press.
  void fullscreen(bool on) {
    if (kIsWeb) {
      webp.setFullscreen(on);
    } else {
      SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge).ignore();
    }
  }
}

final screenControlProvider = Provider<ScreenControl>((ref) => const ScreenControl());
