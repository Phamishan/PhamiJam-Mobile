import 'package:flutter/material.dart';
import 'package:phamijam/widgets/glass_surface.dart';

const Color kBrandGold = Color(0xFFDBA43A);
const Color kErrorRed = Color(0xFFD32F2F);

class AppTheme {
  AppTheme._();

  static ThemeData light({Color? accentColor}) {
    if (accentColor != null) {
      final colorScheme = ColorScheme.fromSeed(
        seedColor: accentColor,
        brightness: Brightness.light,
      );
      return _build(colorScheme);
    }

    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: kBrandGold,
          brightness: Brightness.light,
        ).copyWith(
          primary: const Color(0xFF1C1B1A),
          onPrimary: Colors.white,
          surface: kBrandGold,
          onSurface: Colors.white,
          onSurfaceVariant: const Color(0xFFFCEFD1),
          surfaceContainerLowest: const Color(0xFFE6B850),
          surfaceContainerLow: const Color(0xFFDDAC45),
          surfaceContainer: const Color(0xFFCC9730),
          surfaceContainerHigh: const Color(0xFFBC8A26),
          surfaceContainerHighest: const Color(0xFFAD7E1D),
          error: kErrorRed,
          onError: Colors.white,
        );

    return _build(colorScheme);
  }

  static ThemeData dark({Color? accentColor}) {
    if (accentColor != null) {
      final colorScheme = ColorScheme.fromSeed(
        seedColor: accentColor,
        brightness: Brightness.dark,
      );
      return _build(colorScheme);
    }

    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: kBrandGold,
          brightness: Brightness.dark,
        ).copyWith(
          primary: kBrandGold,
          onPrimary: const Color(0xFF1C1B1A),
          surface: const Color(0xFF1C1B1A),
          onSurface: Colors.white,
          onSurfaceVariant: const Color(0xFFCBBFA8),
          surfaceContainerLowest: const Color(0xFF121110),
          surfaceContainerLow: const Color(0xFF201E1B),
          surfaceContainer: const Color(0xFF2A2724),
          surfaceContainerHigh: const Color(0xFF35312C),
          surfaceContainerHighest: const Color(0xFF413C35),
          error: kErrorRed,
          onError: Colors.white,
        );

    return _build(colorScheme);
  }

  static ThemeData _build(ColorScheme colorScheme) {
    final base = ThemeData(colorScheme: colorScheme, fontFamily: 'Lexend');
    final isDark = colorScheme.brightness == Brightness.dark;
    final fieldRadius = BorderRadius.circular(18);
    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: base.textTheme.titleMedium?.copyWith(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (context) =>
            const _GlassAppBarIcon(kGlassBackIcon),
        closeButtonIconBuilder: (context) =>
            const _GlassAppBarIcon(Icons.close_rounded),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.5 : 0.2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        menuPadding: const EdgeInsets.symmetric(vertical: 5),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        backgroundColor: colorScheme.surfaceContainerHigh,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide.none,
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: fieldRadius,
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: const StadiumBorder(),
        backgroundColor: colorScheme.inverseSurface,
      ),
      cardTheme: base.cardTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}

class _GlassAppBarIcon extends StatelessWidget {
  final IconData icon;

  const _GlassAppBarIcon(this.icon);

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 36,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(18),
        shadow: false,
        child: Center(
          child: Icon(icon, size: icon == kGlassBackIcon ? 17 : 20),
        ),
      ),
    );
  }
}
