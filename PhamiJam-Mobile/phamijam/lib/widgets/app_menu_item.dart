import 'package:flutter/material.dart';

class AppMenuItem<T> extends PopupMenuItem<T> {
  const AppMenuItem({
    super.key,
    super.value,
    super.onTap,
    super.enabled,
    super.height,
    super.padding,
    super.textStyle,
    super.labelTextStyle,
    super.mouseCursor,
    required super.child,
  });

  @override
  PopupMenuItemState<T, AppMenuItem<T>> createState() => _AppMenuItemState<T>();
}

class _AppMenuItemState<T> extends PopupMenuItemState<T, AppMenuItem<T>> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Material(
        type: MaterialType.transparency,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: theme.copyWith(
            hoverColor: onSurface.withValues(alpha: 0.06),
            highlightColor: onSurface.withValues(alpha: 0.10),
            splashColor: onSurface.withValues(alpha: 0.08),
            focusColor: onSurface.withValues(alpha: 0.10),
          ),
          child: super.build(context),
        ),
      ),
    );
  }
}
