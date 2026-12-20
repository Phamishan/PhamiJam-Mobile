import 'package:another_flushbar/flushbar.dart';
import 'package:flutter/material.dart';
import 'package:phamijam/services/log_service.dart';

const EdgeInsets _kMargin = EdgeInsets.symmetric(horizontal: 16, vertical: 8);
const EdgeInsets _kPadding = EdgeInsets.symmetric(horizontal: 18, vertical: 14);
final BorderRadius _kRadius = BorderRadius.circular(28);
const List<BoxShadow> _kShadow = [
  BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 8)),
];

class AppFlushbar {
  const AppFlushbar._();

  static void show(
    BuildContext context,
    String message, {
    required IconData icon,
    required Color backgroundColor,
    required Color foregroundColor,
  }) {
    Flushbar<void>(
      message: message,
      messageColor: foregroundColor,
      icon: Icon(icon, color: foregroundColor),
      duration: const Duration(seconds: 3),
      flushbarPosition: FlushbarPosition.TOP,
      margin: _kMargin,
      padding: _kPadding,
      borderRadius: _kRadius,
      barBlur: 20,
      borderColor: Colors.white.withValues(alpha: 0.14),
      borderWidth: 0.8,
      boxShadows: _kShadow,
      backgroundColor: backgroundColor.withValues(alpha: 0.86),
    ).show(context);
  }

  static void success(BuildContext context, String message) {
    Log.i('ui', 'shown to user: $message');
    final colorScheme = Theme.of(context).colorScheme;
    show(
      context,
      message,
      icon: Icons.check_circle_rounded,
      backgroundColor: colorScheme.primary,
      foregroundColor: colorScheme.onPrimary,
    );
  }

  static void error(BuildContext context, String message) {
    Log.w('ui', 'error shown to user: $message');
    final colorScheme = Theme.of(context).colorScheme;
    show(
      context,
      message,
      icon: Icons.error_rounded,
      backgroundColor: colorScheme.error,
      foregroundColor: colorScheme.onError,
    );
  }

  static void undo(
    BuildContext context,
    String message, {
    required VoidCallback onUndo,
  }) {
    Log.i('ui', 'shown to user (with undo): $message');
    final colorScheme = Theme.of(context).colorScheme;
    late final Flushbar<void> bar;
    bar = Flushbar<void>(
      message: message,
      messageColor: colorScheme.onPrimary,
      icon: Icon(Icons.undo_rounded, color: colorScheme.onPrimary),
      duration: const Duration(seconds: 7),
      flushbarPosition: FlushbarPosition.TOP,
      margin: _kMargin,
      padding: _kPadding,
      borderRadius: _kRadius,
      barBlur: 20,
      borderColor: Colors.white.withValues(alpha: 0.14),
      borderWidth: 0.8,
      boxShadows: _kShadow,
      backgroundColor: colorScheme.primary.withValues(alpha: 0.86),
      mainButton: TextButton(
        onPressed: () {
          bar.dismiss();
          onUndo();
        },
        child: Text(
          'UNDO',
          style: TextStyle(
            color: colorScheme.onPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
    bar.show(context);
  }

  static void info(BuildContext context, String message) {
    Log.i('ui', 'shown to user: $message');
    final colorScheme = Theme.of(context).colorScheme;
    show(
      context,
      message,
      icon: Icons.info_rounded,
      backgroundColor: colorScheme.secondary,
      foregroundColor: colorScheme.onSecondary,
    );
  }
}
