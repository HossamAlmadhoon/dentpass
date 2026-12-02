import 'package:flutter/material.dart';

/// DentPass "Clinic": clean cool white rooms, deep clinic navy for what you can press,
/// and a fresh aqua accent, drawn as a smile line under the word that matters.
class AppColors {
  static const ground = Color(0xFFF5F8FA); // page background: cool clinic white
  static const studio = Color(0xFFEAF0F4); // quiet panels
  static const ink = Color(0xFF15212C); // text
  static const body = Color(0xFF41505C);
  static const muted = Color(0xFF6B7883);
  static const line = Color(0xFFE1E8ED);
  static const field = Color(0xFFCCD6DE);
  static const track = Color(0xFFE3EAEF);

  /// Clinic navy: buttons, the open tab, selected things, dark cards.
  static const brand = Color(0xFF1E3A5C);
  static const brandDeep = Color(0xFF142B47);

  /// Soft navy-tinted panel.
  static const soft = Color(0xFFE8EFF6);

  /// Fresh aqua: the smile line, small highlights on navy, the current step.
  static const accent = Color(0xFF2EC4B6);
  static const accentTint = Color(0xFFDDF5F2);

  /// Good news (accepted, paid, checked in).
  static const nile = Color(0xFF1C7C6F);
  static const nileTint = Color(0xFFDDF2EE);
  static const blue = Color(0xFF2F5DA8);
  static const blueTint = Color(0xFFE3ECFA);
  static const amber = Color(0xFF8A5A00);
  static const amberTint = Color(0xFFFFF0CC);
  static const danger = Color(0xFFB3261E);
  static const dangerTint = Color(0xFFFBE3E1);
}

/// Soft shadow used under floating cards and buttons.
const softShadow = [BoxShadow(color: Color(0x141E3A5C), blurRadius: 26, offset: Offset(0, 10))];
const lightShadow = [BoxShadow(color: Color(0x0F1E3A5C), blurRadius: 14, offset: Offset(0, 4))];

/// Pages fade and drift a little in the reading direction, rather than sliding in whole.
class SoftPageTransitions extends PageTransitionsBuilder {
  const SoftPageTransitions();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    final behind = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.92).animate(behind),
      child: FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(begin: Offset(rtl ? -0.06 : 0.06, 0), end: Offset.zero).animate(curved),
          child: child,
        ),
      ),
    );
  }
}

/// [fontFamily] is only for screenshot tests, which load the same typeface from files.
ThemeData buildTheme({String? fontFamily}) {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      primary: AppColors.brand,
      onPrimary: Colors.white,
      secondary: AppColors.accent,
      onSecondary: AppColors.ink,
      surface: AppColors.ground,
      error: AppColors.danger,
    ),
    scaffoldBackgroundColor: AppColors.ground,
  );

  // Readex Pro: made for easy reading, with Arabic and Latin drawn to match.
  final text = base.textTheme.apply(fontFamily: fontFamily ?? 'Readex', bodyColor: AppColors.ink, displayColor: AppColors.ink);

  OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c, width: w),
      );
  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));

  return base.copyWith(
    textTheme: text,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: SoftPageTransitions(),
      TargetPlatform.iOS: SoftPageTransitions(),
      TargetPlatform.macOS: SoftPageTransitions(),
      TargetPlatform.windows: SoftPageTransitions(),
      TargetPlatform.linux: SoftPageTransitions(),
      TargetPlatform.fuchsia: SoftPageTransitions(),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.ground,
      foregroundColor: AppColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge!.copyWith(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.ink),
    ),
    // Back buttons everywhere are the same white circle
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (context) => const _RoundIcon(Icons.arrow_back_rounded),
      closeButtonIconBuilder: (context) => const _RoundIcon(Icons.close_rounded),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: border(AppColors.field, 1.3),
      enabledBorder: border(AppColors.field, 1.3),
      focusedBorder: border(AppColors.brand, 2),
      errorBorder: border(AppColors.danger, 1.5),
      focusedErrorBorder: border(AppColors.danger, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.brand,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.track,
        minimumSize: const Size.fromHeight(54),
        shape: rounded,
        // Built from the text theme so button labels keep the app's typeface
        textStyle: text.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        foregroundColor: AppColors.brand,
        backgroundColor: Colors.white,
        side: const BorderSide(color: AppColors.field, width: 1.3),
        shape: rounded,
        textStyle: text.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.brand,
        textStyle: text.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: AppColors.brand,
      checkmarkColor: Colors.white,
      side: const BorderSide(color: AppColors.field),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      // White text on the plum when selected (chips resolve a state colour in their label)
      labelStyle: text.labelLarge!.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : AppColors.ink),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: Colors.white,
        selectedBackgroundColor: AppColors.brand,
        selectedForegroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        side: const BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        minimumSize: const Size(0, 46),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.brand : AppColors.track),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.brand, linearTrackColor: AppColors.track),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: AppColors.soft),
    cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      contentTextStyle: text.bodyMedium!.copyWith(color: Colors.white),
    ),
  );
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        width: 42,
        height: 42,
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: lightShadow),
        child: Icon(icon, size: 21, color: AppColors.ink),
      );
}
