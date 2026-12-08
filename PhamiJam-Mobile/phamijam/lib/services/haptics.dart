import 'package:flutter/services.dart';

class Haptics {
  Haptics._();
  static void tap() => HapticFeedback.selectionClick();
  static void confirm() => HapticFeedback.lightImpact();
  static void swipe() => HapticFeedback.mediumImpact();
}
