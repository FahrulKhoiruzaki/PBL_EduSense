import 'package:flutter/material.dart';

/// Ocean Blue: warna semantik untuk kedua aplikasi dan semua peran.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.ink,
    required this.sl,
    required this.st,
    required this.si,
    required this.mi,
    required this.fo,
    required this.su,
    required this.bg,
    required this.danger,
    required this.primary,
    required this.onPrimary,
    required this.primarySoft,
    required this.accent,
    required this.amber,
    required this.secondaryInk,
    required this.success,
    required this.info,
    required this.warning,
    required this.chartNumerasi,
    required this.chartAttendance,
    required this.chartSubject,
  });

  final Color ink, sl, st, si, mi, fo, su, bg;
  final Color danger, primary, onPrimary, primarySoft, accent;
  final Color amber, secondaryInk, success, info, warning;
  final Color chartNumerasi, chartAttendance, chartSubject;

  static const light = AppColors(
    ink: Color(0xFF173448),
    sl: Color(0xFF39596D),
    st: Color(0xFF526B7C),
    si: Color(0xFF8298A7),
    mi: Color(0xFFD5E5EC),
    fo: Color(0xFFEAF4F8),
    su: Color(0xFFFFFFFF),
    bg: Color(0xFFEAF4F8),
    danger: Color(0xFFAD363A),
    primary: Color(0xFF1976A5),
    onPrimary: Color(0xFFFFFFFF),
    primarySoft: Color(0xFFD5EDF6),
    accent: Color(0xFF35A7C8),
    amber: Color(0xFF94620E),
    secondaryInk: Color(0xFF19607F),
    success: Color(0xFF16643E),
    info: Color(0xFF225F8A),
    warning: Color(0xFF825610),
    chartNumerasi: Color(0xFFD86632),
    chartAttendance: Color(0xFF009867),
    chartSubject: Color(0xFFAD7B00),
  );
  static const dark = AppColors(
    ink: Color(0xFFE8F1F7),
    sl: Color(0xFFBED2DF),
    st: Color(0xFFA1BACB),
    si: Color(0xFF628298),
    mi: Color(0xFF24445C),
    fo: Color(0xFF101D2B),
    su: Color(0xFF172A3D),
    bg: Color(0xFF101D2B),
    danger: Color(0xFFFF9DA0),
    primary: Color(0xFF54B8D0),
    onPrimary: Color(0xFF101D2B),
    primarySoft: Color(0xFF24445C),
    accent: Color(0xFF54B8D0),
    amber: Color(0xFFE9B959),
    secondaryInk: Color(0xFFA5D9EF),
    success: Color(0xFF7FD5A6),
    info: Color(0xFF95C9EC),
    warning: Color(0xFFF2C46E),
    chartNumerasi: Color(0xFFD95926),
    chartAttendance: Color(0xFF199E70),
    chartSubject: Color(0xFFC98500),
  );

  Color get chartLiterasi => primary == dark.primary
      ? const Color(0xFF3987E5)
      : const Color(0xFF2476BA);
  static const darkCardStart = Color(0xFF123B5D);
  static const darkCardEnd = Color(0xFF102D43);
  static const onDarkCard = Color(0xFFFAFDFF);
  static const onDarkCardMuted = Color(0xFFCCE0EA);
  static const onDarkCardBorder = Color(0xFF89A7BA);

  @override
  AppColors copyWith({
    Color? ink,
    Color? sl,
    Color? st,
    Color? si,
    Color? mi,
    Color? fo,
    Color? su,
    Color? bg,
    Color? danger,
    Color? primary,
    Color? onPrimary,
    Color? primarySoft,
    Color? accent,
    Color? amber,
    Color? secondaryInk,
    Color? success,
    Color? info,
    Color? warning,
    Color? chartNumerasi,
    Color? chartAttendance,
    Color? chartSubject,
  }) {
    return AppColors(
      ink: ink ?? this.ink,
      sl: sl ?? this.sl,
      st: st ?? this.st,
      si: si ?? this.si,
      mi: mi ?? this.mi,
      fo: fo ?? this.fo,
      su: su ?? this.su,
      bg: bg ?? this.bg,
      danger: danger ?? this.danger,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primarySoft: primarySoft ?? this.primarySoft,
      accent: accent ?? this.accent,
      amber: amber ?? this.amber,
      secondaryInk: secondaryInk ?? this.secondaryInk,
      success: success ?? this.success,
      info: info ?? this.info,
      warning: warning ?? this.warning,
      chartNumerasi: chartNumerasi ?? this.chartNumerasi,
      chartAttendance: chartAttendance ?? this.chartAttendance,
      chartSubject: chartSubject ?? this.chartSubject,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      ink: Color.lerp(ink, other.ink, t)!,
      sl: Color.lerp(sl, other.sl, t)!,
      st: Color.lerp(st, other.st, t)!,
      si: Color.lerp(si, other.si, t)!,
      mi: Color.lerp(mi, other.mi, t)!,
      fo: Color.lerp(fo, other.fo, t)!,
      su: Color.lerp(su, other.su, t)!,
      bg: Color.lerp(bg, other.bg, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      secondaryInk: Color.lerp(secondaryInk, other.secondaryInk, t)!,
      success: Color.lerp(success, other.success, t)!,
      info: Color.lerp(info, other.info, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      chartNumerasi: Color.lerp(chartNumerasi, other.chartNumerasi, t)!,
      chartAttendance: Color.lerp(chartAttendance, other.chartAttendance, t)!,
      chartSubject: Color.lerp(chartSubject, other.chartSubject, t)!,
    );
  }
}

extension AppThemeContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
  TextTheme get _text => Theme.of(this).textTheme;

  TextStyle get styleH1 => _text.headlineLarge!;
  TextStyle get styleH1Small => _text.headlineMedium!;
  TextStyle get styleH2 => _text.titleLarge!;
  TextStyle get styleBig => _text.displayMedium!;
  TextStyle get styleNum => _text.headlineSmall!;
  TextStyle get styleBold => _text.titleMedium!;
  TextStyle get styleBody => _text.bodyMedium!;
  TextStyle get styleMedium => _text.bodyLarge!;
  TextStyle get styleMuted => _text.bodyMedium!.copyWith(color: colors.st);
  TextStyle get styleSoft => _text.bodyMedium!.copyWith(color: colors.sl);
  TextStyle get styleCaption => _text.bodySmall!;
  TextStyle get styleKick => _text.labelLarge!;
  TextStyle get styleBadge => _text.labelMedium!;
  TextStyle get styleError => _text.bodySmall!.copyWith(color: colors.danger);
}

abstract final class AppTheme {
  static ThemeData get light => _build(AppColors.light, Brightness.light);
  static ThemeData get dark => _build(AppColors.dark, Brightness.dark);
  static ThemeData get guruMapelDark => dark;

  static TextTheme _textTheme(AppColors c) {
    TextStyle inter(
      double size,
      FontWeight weight, {
      required double height,
      double letterSpacing = 0,
      Color? color,
      bool tabular = false,
    }) {
      return TextStyle(
        fontFamily: 'Inter',
        fontSize: size,
        fontWeight: weight,
        height: height / size,
        letterSpacing: letterSpacing,
        color: color ?? c.ink,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );
    }

    return TextTheme(
      displayMedium: inter(
        36,
        FontWeight.w600,
        height: 40,
        letterSpacing: -1.08,
        tabular: true,
      ),
      headlineLarge: inter(
        32,
        FontWeight.w700,
        height: 38,
        letterSpacing: -0.96,
      ),
      headlineMedium: inter(
        28,
        FontWeight.w700,
        height: 34,
        letterSpacing: -0.84,
      ),
      headlineSmall: inter(22, FontWeight.w600, height: 26, tabular: true),
      titleLarge: inter(18, FontWeight.w600, height: 24, letterSpacing: -0.18),
      titleMedium: inter(14, FontWeight.w700, height: 20),
      bodyLarge: inter(14, FontWeight.w500, height: 20),
      bodyMedium: inter(14, FontWeight.w400, height: 20),
      bodySmall: inter(12, FontWeight.w400, height: 20, color: c.st),
      labelLarge: inter(13, FontWeight.w600, height: 16, color: c.st),
      labelMedium: inter(12, FontWeight.w600, height: 16),
    );
  }

  static ThemeData _build(AppColors c, Brightness brightness) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primarySoft,
      onPrimaryContainer: c.ink,
      secondary: c.accent,
      onSecondary: AppColors.darkCardEnd,
      tertiary: c.amber,
      onTertiary: brightness == Brightness.dark ? c.bg : Colors.white,
      error: c.danger,
      onError: brightness == Brightness.dark ? c.bg : Colors.white,
      surface: c.su,
      onSurface: c.ink,
      onSurfaceVariant: c.st,
      outline: c.si,
      outlineVariant: c.mi,
      surfaceContainer: brightness == Brightness.dark ? c.mi : c.fo,
      surfaceContainerHighest: c.mi,
    );

    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
      materialTapTargetSize: MaterialTapTargetSize.padded,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.fo,
      canvasColor: c.su,
      textTheme: _textTheme(c),
      extensions: [c],
      splashColor: c.primarySoft,
      highlightColor: c.primarySoft.withAlpha(140),
      focusColor: c.primarySoft,
      hoverColor: c.primarySoft.withAlpha(110),
      dividerColor: c.mi,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.su,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        hintStyle: TextStyle(color: c.st),
        border: border(c.si),
        enabledBorder: border(c.si),
        focusedBorder: border(c.primary, 2),
        errorBorder: border(c.danger),
        focusedErrorBorder: border(c.danger, 2),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: c.su,
        selectedItemColor: c.primary,
        unselectedItemColor: c.st,
        selectedLabelStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        type: BottomNavigationBarType.fixed,
        showUnselectedLabels: true,
        elevation: 0,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.su,
        modalBackgroundColor: c.su,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.su,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.primary,
        selectionColor: c.primary.withAlpha(70),
        selectionHandleColor: c.primary,
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.primary : null,
        ),
        checkColor: WidgetStatePropertyAll(c.onPrimary),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.onPrimary : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.primary : null,
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.primary : c.st,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.primary,
        linearTrackColor: c.mi,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.primary),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: c.ink,
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: TextStyle(fontFamily: 'Inter', fontSize: 12, color: c.su),
      ),
      dataTableTheme: DataTableThemeData(
        headingTextStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: c.sl,
        ),
        dividerThickness: 1,
      ),
      chipTheme: ChipThemeData(
        selectedColor: c.primarySoft,
        checkmarkColor: c.primary,
        side: BorderSide(color: c.si),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.ink,
          minimumSize: const Size.square(kMinInteractiveDimension),
        ),
      ),
    );
  }
}
