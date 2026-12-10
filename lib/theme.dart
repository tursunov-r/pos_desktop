import 'package:material_ui/material_ui.dart';

/// Matches the real admin site's brand (admin.domikosha.kz
/// assets/backend/admin/css/theme-v2.css) and admin_mobile's theme.dart -
/// same green palette/logo everywhere, adapted to a desktop layout.
const Color primaryColor = Color(0xFF18A06B);
const Color primaryDark = Color(0xFF0F3D2E);
const Color secondaryColor = Color(0xFFF58300);
const double radiusDefault = 10.0;

ThemeData buildAppTheme() {
  return ThemeData(
    fontFamily: 'TitilliumWeb',
    primaryColor: primaryColor,
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF4FAF7),
    hintColor: const Color(0xFFA7A7A7),
    cardColor: const Color(0xFFFFFFFF),
    splashColor: Colors.transparent,
    colorScheme: ColorScheme.light(
      primary: primaryColor,
      secondary: secondaryColor,
      error: const Color(0xFFFF5A5A),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: primaryColor,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: primaryColor.withValues(alpha: 0.15)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: primaryColor.withValues(alpha: 0.15)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: primaryColor, width: 1.5),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radiusDefault),
        side: BorderSide(color: primaryColor.withValues(alpha: 0.15)),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: Colors.white,
      indicatorColor: primaryColor.withValues(alpha: 0.15),
      selectedIconTheme: const IconThemeData(color: primaryColor),
      selectedLabelTextStyle: const TextStyle(color: primaryColor, fontWeight: FontWeight.w600),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: secondaryColor,
      foregroundColor: Colors.white,
    ),
  );
}
