import 'package:flutter/material.dart';

/// DentPass "Porcelain": light porcelain rooms, glove indigo for what you can press,
/// scrub teal for good news and lamp yellow for light. Each kind of slot has its own soft colour.
class AppColors {
  static const ground = Color(0xFFF6F7FB); // page background: porcelain
  static const studio = Color(0xFFEEF0F8); // quiet fills, behind artwork
  static const ink = Color(0xFF1B1D2A); // text
  static const body = Color(0xFF454A5E);
  static const muted = Color(0xFF6A7086);
  static const line = Color(0xFFE5E7F0);
  static const field = Color(0xFFD4D7E4);
  static const track = Color(0xFFE7E9F2);

  /// Glove indigo: buttons, the open tab, selected things.
  static const glove = Color(0xFF4B45C6);
  static const gloveTint = Color(0xFFECEBFD);

  /// Lamp yellow: highlights and the light of the clinic. Always with ink text on it.
  static const lamp = Color(0xFFFFCB57);
  static const lampTint = Color(0xFFFFF4D6);

  /// Kept name for "good news" colour (accepted, paid, checked in): scrub teal.
  static const nile = Color(0xFF0E8A82);
  static const nileTint = Color(0xFFDDF4F1);

  /// Earlier name for the accent; now the lamp yellow.
  static const mint = lamp;
  static const blue = Color(0xFF3B4FA8);
  static const blueTint = Color(0xFFE5E9FA);
  static const amber = Color(0xFF8A5A00);
  static const amberTint = Color(0xFFFFF0CC);
  static const coral = Color(0xFFD84C6A);
  static const coralTint = Color(0xFFFCE4EA);
  static const danger = Color(0xFFB3261E);
  static const dangerTint = Color(0xFFFBE3E1);
}

/// Soft shadow used under floating cards and buttons.
const softShadow = [BoxShadow(color: Color(0x1A3A3F8F), blurRadius: 30, offset: Offset(0, 12))];
const lightShadow = [BoxShadow(color: Color(0x123A3F8F), blurRadius: 18, offset: Offset(0, 6))];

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
      seedColor: AppColors.glove,
      primary: AppColors.glove,
      onPrimary: Colors.white,
      secondary: AppColors.lamp,
      onSecondary: AppColors.ink,
      surface: AppColors.ground,
      error: AppColors.danger,
    ),
    scaffoldBackgroundColor: AppColors.ground,
  );

  // Readex Pro: made for easy reading, with Arabic and Latin drawn to match.
  final text = base.textTheme.apply(fontFamily: fontFamily ?? 'Readex', bodyColor: AppColors.ink, displayColor: AppColors.ink);

  OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: c, width: w),
      );
  const pill = StadiumBorder();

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
      border: border(AppColors.line, 1.5),
      enabledBorder: border(AppColors.line, 1.5),
      focusedBorder: border(AppColors.glove, 2),
      errorBorder: border(AppColors.danger, 1.5),
      focusedErrorBorder: border(AppColors.danger, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.glove,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.track,
        minimumSize: const Size.fromHeight(56),
        shape: pill,
        // Built from the text theme so button labels keep the app's typeface
        textStyle: text.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        foregroundColor: AppColors.ink,
        backgroundColor: Colors.white,
        side: const BorderSide(color: AppColors.field, width: 1.5),
        shape: pill,
        textStyle: text.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.glove,
        textStyle: text.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: AppColors.gloveTint,
      side: WidgetStateBorderSide.resolveWith(
          (s) => BorderSide(color: s.contains(WidgetState.selected) ? AppColors.glove : AppColors.line)),
      shape: pill,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      labelStyle: WidgetStateTextStyle.resolveWith((s) => text.labelLarge!.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: s.contains(WidgetState.selected) ? AppColors.glove : AppColors.ink,
          )),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: Colors.white,
        selectedBackgroundColor: AppColors.glove,
        selectedForegroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        side: const BorderSide(color: AppColors.line),
        shape: pill,
        minimumSize: const Size(0, 48),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.glove : AppColors.track),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.glove, linearTrackColor: AppColors.track),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: AppColors.gloveTint),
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
