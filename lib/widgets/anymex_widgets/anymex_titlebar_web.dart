import 'package:flutter/widgets.dart';

/// Browser windows own their title bar and fullscreen controls.
///
/// Keep the same surface as the native title bar so shared widgets can call
/// these methods without importing desktop-only APIs.
class AnymeXTitleBar {
  static final ValueNotifier<bool> isFullScreen = ValueNotifier(false);
  static final ValueNotifier<bool> isMaximized = ValueNotifier(false);
  static final ValueNotifier<bool> isFocused = ValueNotifier(true);

  static bool get isSupported => false;

  static Future<void> initialize() async {}

  static void listenToWin32() {}

  static Widget titleBar() => const SizedBox.shrink();

  static Future<void> setFullScreen(bool enable) async {}

  static Future<void> toggleFullScreen() async {}
}
