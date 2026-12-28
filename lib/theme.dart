import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Цвета дизайна ServiceBook (светлый современный стиль).
class AppColors {
  static const bg = Color(0xFFF4F6FA);
  static const bgDark = Color(0xFF12161D);
  static const cardDark = Color(0xFF1B2029);
  static const muted = Color(0xFF5B6576);
  static const line = Color(0xFFE6E9EF);
  static const lineDark = Color(0xFF2A303B);

  // статусы: точка, фон плашки, текст плашки
  static const red = Color(0xFFD64545), redBg = Color(0xFFFBE4E4), redFg = Color(0xFF8E2A2A);
  static const amber = Color(0xFFE0A100), amberBg = Color(0xFFFDF1D6), amberFg = Color(0xFF8A5A00);
  static const green = Color(0xFF2E9E5B), greenBg = Color(0xFFE2F4EA), greenFg = Color(0xFF1E6B42);
  static const blueBg = Color(0xFFE6EFFC), blueFg = Color(0xFF1557AE);
  static const greyBg = Color(0xFFEEF0F4);
  static const done = Color(0xFF1E8A4F);
}

/// Тема приложения: светлая и тёмная, шрифт Manrope, белые скруглённые карточки на сером фоне.
ThemeData buildTheme(Color seed, Brightness b) {
  final dark = b == Brightness.dark;
  final generated = ColorScheme.fromSeed(seedColor: seed, brightness: b);
  final scheme = dark ? generated : generated.copyWith(primary: seed, surface: Colors.white);
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: b);
  final t = GoogleFonts.manropeTextTheme(base.textTheme);
  final text = t.copyWith(
    headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
    titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w800),
    titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w700),
  );
  final bg = dark ? AppColors.bgDark : AppColors.bg;
  final card = dark ? AppColors.cardDark : Colors.white;
  final line = dark ? AppColors.lineDark : AppColors.line;
  final r14 = BorderRadius.circular(14);
  final fieldLine = dark ? const Color(0xFF4A5363) : const Color(0xFFB7BFCC);

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: bg,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 22, color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: dark ? scheme.primaryContainer : AppColors.blueBg,
      labelTextStyle: WidgetStatePropertyAll(text.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: text.titleSmall,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 44),
        shape: RoundedRectangleBorder(borderRadius: r14),
        side: BorderSide(color: line, width: 1.5),
        textStyle: text.titleSmall,
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: text.labelLarge)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    // Поля ввода — всегда в рамке, название сразу в верхнем левом углу рамки.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      labelStyle: TextStyle(color: dark ? null : AppColors.muted, fontWeight: FontWeight.w600),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((st) => TextStyle(
            color: st.contains(WidgetState.focused) ? scheme.primary : (dark ? null : AppColors.muted),
            fontWeight: FontWeight.w700,
          )),
      hintStyle: TextStyle(color: (dark ? Colors.white : AppColors.muted).withValues(alpha: 0.6)),
      border: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: fieldLine, width: 1.5)),
      enabledBorder: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: fieldLine, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: scheme.primary, width: 2)),
      errorBorder: OutlineInputBorder(borderRadius: r14, borderSide: BorderSide(color: scheme.error, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: r14),
        side: BorderSide(color: line),
        selectedBackgroundColor: dark ? scheme.primaryContainer : AppColors.blueBg,
        selectedForegroundColor: dark ? scheme.onPrimaryContainer : AppColors.blueFg,
        textStyle: text.labelLarge,
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      labelStyle: text.labelLarge,
      showCheckmark: false,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      side: BorderSide(color: dark ? AppColors.muted : const Color(0xFFC3C9D4), width: 2),
    ),
    dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(
      iconColor: dark ? null : AppColors.muted,
      titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: scheme.onSurface),
      subtitleTextStyle: text.bodySmall?.copyWith(color: dark ? null : AppColors.muted, fontSize: 13),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: line,
      color: AppColors.done,
      linearMinHeight: 8,
    ),
  );
}
