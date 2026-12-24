import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

/// Small vibrations, one meaning each. The phone's own touch-vibration setting
/// still has the last word.
class Haptics {
  static const offKey = 'noHaptics';

  static void _play(Future<void> Function() feel) {
    if (Hive.isBoxOpen('app') && Hive.box<dynamic>('app').get(offKey) != true) {
      feel();
    }
  }

  /// Choosing something: a tab, a chip, a switch.
  static void tick() => _play(HapticFeedback.selectionClick);

  /// Pressing a main button.
  static void tap() => _play(HapticFeedback.lightImpact);

  /// Something with weight: a like, a delete, a long press.
  static void firm() => _play(HapticFeedback.mediumImpact);

  static void success() => _play(HapticFeedback.successNotification);
  static void error() => _play(HapticFeedback.errorNotification);
}
