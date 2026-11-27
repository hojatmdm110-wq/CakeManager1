// ============================================================
// theme.dart - تم Material 3 با پالت پویا و حالت تاریک
// ============================================================
import 'package:flutter/material.dart';
import 'constants.dart';

class AppTheme {
  // رنگ‌های فعلی بر اساس پالت انتخاب‌شده
  static Color primaryColor = AppColors.primary;
  static Color primaryLightColor = AppColors.primaryLight;
  static Color secondaryColor = AppColors.primaryLight;
  static Color accentColor = AppColors.accent;

  static void applyPalette(String id) {
    // v38: پشتیبانی از پالت دستی — اگر id با 'custom:' شروع شود، از رنگ ذخیره‌شده استفاده می‌کند.
    if (id.startsWith('custom:')) {
      final hex = id.substring(7);
      final primary = _hexToColor(hex);
      if (primary != null) {
        applyCustomPalette(primary);
        return;
      }
    }
    final p = colorPalettes.firstWhere((x) => x.id == id, orElse: () => colorPalettes.first);
    primaryColor = p.primary;
    primaryLightColor = p.primaryLight;
    secondaryColor = p.secondary;
    accentColor = p.accent;
  }

  // ---- v38: اعمال پالت دستی از یک رنگ مشخص ----
  // از رنگ اصلی، رنگ‌های روشن‌تر (primaryLight) و ثانویه (secondary) مشتق می‌شوند.
  static void applyCustomPalette(Color primary) {
    primaryColor = primary;
    primaryLightColor = Color.lerp(primary, Colors.white, 0.25)!;
    secondaryColor = Color.lerp(primary, Colors.white, 0.45)!;
    // accent: رنگ مکمل (با چرخش hue 180 درجه) برای کنتراست
    final hsl = HSLColor.fromColor(primary);
    final accentHue = (hsl.hue + 180) % 360;
    accentColor = HSLColor.fromAHSL(1.0, accentHue, hsl.saturation, hsl.lightness.clamp(0.4, 0.65)).toColor();
  }

  static Color? _hexToColor(String hex) {
    final h = hex.replaceAll('#', '');
    if (h.length != 6 && h.length != 8) return null;
    try {
      final v = int.parse(h.length == 8 ? h : 'FF$h', radix: 16);
      return Color(v);
    } catch (_) {
      return null;
    }
  }

  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness mode) {
    final isDark = mode == Brightness.dark;
    final primary = primaryColor;
    final bg = isDark ? const Color(0xFF1A1410) : AppColors.bg;
    final surface = isDark ? const Color(0xFF241C16) : Colors.white;
    final onSurface = isDark ? const Color(0xFFE8DFD3) : const Color(0xFF3D2B1F);
    final subText = isDark ? const Color(0xFFB5A895) : const Color(0xFF6B5D4F);
    final fieldBg = isDark ? const Color(0xFF2D251E) : const Color(0xFFFAF6F1);
    final borderColor = isDark ? const Color(0xFF3D3329) : const Color(0xFFD8CCB8);

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Vazirmatn',
      brightness: mode,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        primary: primary,
        secondary: primaryLightColor,
        surface: surface,
        error: AppColors.danger,
        brightness: mode,
      ).copyWith(
        surface: bg,
        surfaceContainerLowest: surface,
        surfaceContainerLow: isDark ? const Color(0xFF2A211A) : const Color(0xFFFDFBF8),
        surfaceContainer: isDark ? const Color(0xFF332921) : const Color(0xFFF7F2EC),
        surfaceContainerHigh: isDark ? const Color(0xFF3D3026) : const Color(0xFFF1EAE0),
        surfaceContainerHighest: isDark ? const Color(0xFF48382C) : const Color(0xFFEBE3D6),
      ),
      scaffoldBackgroundColor: bg,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 19, fontWeight: FontWeight.w700, color: Colors.white),
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
      ),
      cardTheme: CardTheme(
        color: surface,
        elevation: AppSizes.cardElevation,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSizes.radius),
          side: BorderSide(color: borderColor.withOpacity(0.5), width: 0.8),
        ),
        margin: EdgeInsets.zero,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSizes.radiusSm)),
          textStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(color: primary, width: 1.2),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSizes.radiusSm)),
          textStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fieldBg,
        // v39: فاصله‌گذاری بهتر — فیلدها به هم نمی‌چسبن
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        labelStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, color: subText),
        hintStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, color: subText.withOpacity(0.7)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusSm),
          borderSide: BorderSide(color: borderColor, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusSm),
          borderSide: BorderSide(color: borderColor, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusSm),
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusSm),
          borderSide: const BorderSide(color: AppColors.danger, width: 1.2),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSizes.radius)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isDark ? const Color(0xFF332921) : const Color(0xFFF1EAE0),
        labelStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        titleTextStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w600, color: onSurface),
        subtitleTextStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, color: subText),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        selectedIconTheme: IconThemeData(color: primary, size: 26),
        unselectedIconTheme: IconThemeData(color: subText, size: 22),
        selectedLabelTextStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: primary),
        unselectedLabelTextStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: subText),
      ),
      textTheme: TextTheme(
        displayLarge: TextStyle(fontFamily: 'Vazirmatn', fontSize: 32, fontWeight: FontWeight.w700, color: onSurface),
        displayMedium: TextStyle(fontFamily: 'Vazirmatn', fontSize: 28, fontWeight: FontWeight.w700, color: onSurface),
        displaySmall: TextStyle(fontFamily: 'Vazirmatn', fontSize: 24, fontWeight: FontWeight.w700, color: onSurface),
        headlineMedium: TextStyle(fontFamily: 'Vazirmatn', fontSize: 20, fontWeight: FontWeight.w700, color: onSurface),
        headlineSmall: TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w600, color: onSurface),
        titleLarge: TextStyle(fontFamily: 'Vazirmatn', fontSize: 17, fontWeight: FontWeight.w700, color: onSurface),
        titleMedium: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w600, color: onSurface),
        titleSmall: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600, color: onSurface),
        bodyLarge: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, height: 1.6, color: onSurface),
        bodyMedium: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, height: 1.6, color: onSurface),
        bodySmall: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: subText),
        labelLarge: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600, color: onSurface),
        labelSmall: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: subText),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2D251E) : const Color(0xFF3D2B1F),
        contentTextStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSizes.radiusSm)),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSizes.radius)),
        titleTextStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w700, color: onSurface),
        contentTextStyle: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, height: 1.6, color: onSurface),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppSizes.radiusLg)),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: primary,
        unselectedItemColor: subText,
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
        selectedLabelStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11),
      ),
    );
  }
}
