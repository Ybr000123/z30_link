import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// iOS-inspired design tokens & theme builders for Light / Dark modes.
class IosPalette {
  IosPalette._();

  static const Color nikonYellow = Color(0xFFF5B800);
  static const Color nikonYellowDeep = Color(0xFFC99200);
  static const Color iosRed = Color(0xFFFF3B30);
  static const Color iosGreen = Color(0xFF34C759);
  static const Color iosBlue = Color(0xFF007AFF);

  static Color accent(Brightness brightness) =>
      brightness == Brightness.dark ? nikonYellow : nikonYellowDeep;

  static Color groupedBackground(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xFF000000)
          : const Color(0xFFF2F2F7);

  static Color cardBackground(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xFF1C1C1E)
          : const Color(0xFFFFFFFF);

  static Color secondaryFill(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xFF2C2C2E)
          : const Color(0xFFE5E5EA);

  static Color separator(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xFF38383A)
          : const Color(0xFFD1D1D6);

  static Color label(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xFFFFFFFF)
          : const Color(0xFF111111);

  static Color secondaryLabel(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xFF98989F)
          : const Color(0xFF6C6C70);

  static Color tabBarBackground(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xE6161618)
          : const Color(0xF0F9F9FB);

  static Color headerBackground(Brightness brightness) =>
      brightness == Brightness.dark
          ? const Color(0xFF121214)
          : const Color(0xFFFFFFFF);
}

class IosTheme {
  IosTheme._();

  static ThemeData light() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: IosPalette.groupedBackground(Brightness.light),
      colorScheme: ColorScheme.fromSeed(
        seedColor: IosPalette.nikonYellowDeep,
        brightness: Brightness.light,
      ).copyWith(
        primary: IosPalette.nikonYellowDeep,
        surface: IosPalette.cardBackground(Brightness.light),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFFFFFFF),
        foregroundColor: Color(0xFF111111),
        elevation: 0,
      ),
      dividerColor: IosPalette.separator(Brightness.light),
    );
  }

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: IosPalette.groupedBackground(Brightness.dark),
      colorScheme: ColorScheme.fromSeed(
        seedColor: IosPalette.nikonYellow,
        brightness: Brightness.dark,
      ).copyWith(
        primary: IosPalette.nikonYellow,
        surface: IosPalette.cardBackground(Brightness.dark),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF121214),
        foregroundColor: Color(0xFFFFFFFF),
        elevation: 0,
      ),
      dividerColor: IosPalette.separator(Brightness.dark),
    );
  }
}

/// Frosted glass container inspired by iOS overlay controls (safe for dark video views).
class IosGlassPill extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? tintColor;
  final Color? borderColor;

  const IosGlassPill({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.borderRadius = 999,
    this.tintColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: tintColor ?? Colors.black.withValues(alpha: 0.48),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: borderColor ?? Colors.white.withValues(alpha: 0.16),
              width: 0.8,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Grouped iOS inset card used in Settings and modals.
class IosGroupedCard extends StatelessWidget {
  final List<Widget> children;

  const IosGroupedCard({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Material(
      color: IosPalette.cardBackground(brightness),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: IosPalette.separator(brightness).withValues(alpha: 0.45),
          width: 0.6,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}
