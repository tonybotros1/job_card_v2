import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colour tokens shared by the web portal and the phone app.
class AppColors {
  static const brand = Color(0xFFEA2027);
  static const brandDark = Color(0xFFC4151B);
  static const brandTint = Color(0xFFFDECEC);

  static const bg = Color(0xFFF5F6F8);
  static const surface = Colors.white;
  static const border = Color(0xFFE6E8EC);
  static const hover = Color(0xFFF9FAFB);

  static const text = Color(0xFF141A24);
  static const muted = Color(0xFF6B7280);
  static const subtle = Color(0xFF9AA3AF);

  static const green = Color(0xFF16A34A);
  static const greenTint = Color(0xFFE7F6EC);
  static const blue = Color(0xFF2563EB);
  static const blueTint = Color(0xFFE8EFFF);
  static const amber = Color(0xFFD97706);
  static const amberTint = Color(0xFFFEF3E2);
  static const purple = Color(0xFF7C3AED);
  static const purpleTint = Color(0xFFF1EAFE);
  static const teal = Color(0xFF0D9488);
  static const tealTint = Color(0xFFE0F5F3);
}

class AppSpace {
  static const page = 24.0;
  static const gap = 16.0;
  static const radius = 12.0;
  static const contentMaxWidth = 1440.0;
}

/// Breakpoints shared by the shell and the pages.
class AppBreakpoints {
  /// Side navigation shown expanded with labels.
  static const wide = 1100.0;

  /// Side navigation shown as an icon rail; below this it becomes a drawer.
  static const medium = 760.0;
}

ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorSchemeSeed: AppColors.brand,
    scaffoldBackgroundColor: AppColors.bg,
  );
  final textTheme = GoogleFonts.interTextTheme(base.textTheme).apply(
    bodyColor: AppColors.text,
    displayColor: AppColors.text,
  );
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
  );

  return base.copyWith(
    textTheme: textTheme,
    colorScheme: base.colorScheme.copyWith(
      primary: AppColors.brand,
      onPrimary: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.text,
      outline: AppColors.border,
    ),
    dividerColor: AppColors.border,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpace.radius),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: const TextStyle(color: AppColors.subtle),
      labelStyle: const TextStyle(color: AppColors.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.brand, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.brand),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.brand,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.brand.withValues(alpha: 0.5),
        disabledForegroundColor: Colors.white,
        elevation: 0,
        shape: rounded,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        textStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.text,
        side: const BorderSide(color: AppColors.border),
        shape: rounded,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        textStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.brand,
        shape: rounded,
        textStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: AppColors.muted),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titleTextStyle: GoogleFonts.inter(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
      ),
      contentTextStyle: GoogleFonts.inter(fontSize: 14, color: AppColors.muted),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.text,
      contentTextStyle: GoogleFonts.inter(color: Colors.white, fontSize: 14),
      shape: rounded,
      width: 420,
    ),
    drawerTheme: const DrawerThemeData(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.text,
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle: GoogleFonts.inter(color: Colors.white, fontSize: 12),
    ),
  );
}

/// The phone theme: the same tokens applied to the phone layout - white app
/// bars, light grey background, white surfaces.
ThemeData buildPhoneTheme() {
  final base = buildAppTheme();
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text),
      iconTheme: const IconThemeData(color: AppColors.text),
      shape: const Border(bottom: BorderSide(color: AppColors.border)),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: AppColors.brand,
      thumbColor: AppColors.brand,
      inactiveTrackColor: AppColors.border,
      valueIndicatorColor: AppColors.text,
    ),
    listTileTheme: const ListTileThemeData(iconColor: AppColors.muted, textColor: AppColors.text),
    snackBarTheme: base.snackBarTheme.copyWith(width: null),
  );
}
