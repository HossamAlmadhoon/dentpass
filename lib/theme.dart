import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// DentPass "Enamel": ice white, near-black ink and one fresh mint accent.
class AppColors {
  static const ground = Color(0xFFF5F7F8);
  static const studio = Color(0xFFECF0F3); // behind artwork and photos
  static const ink = Color(0xFF0F1419);
  static const body = Color(0xFF3B4650);
  static const muted = Color(0xFF5E6A75);
  static const line = Color(0xFFE3E8EC);
  static const field = Color(0xFFD5DCE2);
  static const track = Color(0xFFE4EAEE);

  /// The accent: fills, selected chips, the active tab. Always with ink text on top.
  static const mint = Color(0xFF5BF0C6);

  /// Positive text and icons on white (accepted, paid, checked in). Readable mint.
  static const nile = Color(0xFF0B7A5C);
  static const nileTint = Color(0xFFDDFBF1);
  static const blue = Color(0xFF2B4C7E);
  static const blueTint = Color(0xFFE3EAF5);
  static const amber = Color(0xFF7A4A0A);
  static const amberTint = Color(0xFFF8EBD3);
  static const danger = Color(0xFFB3261E);
  static const dangerTint = Color(0xFFFBE3E1);
}

/// Soft shadow used under floating cards and buttons.
const softShadow = [BoxShadow(color: Color(0x140F1419), blurRadius: 30, offset: Offset(0, 14))];
const lightShadow = [BoxShadow(color: Color(0x0D0F1419), blurRadius: 16, offset: Offset(0, 6))];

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
      seedColor: AppColors.mint,
      primary: AppColors.ink,
      onPrimary: Colors.white,
      secondary: AppColors.mint,
      onSecondary: AppColors.ink,
      surface: AppColors.ground,
      error: AppColors.danger,
    ),
    scaffoldBackgroundColor: AppColors.ground,
  );

  // Alexandria: a modern geometric face that covers Arabic and Latin alike.
  final text = (fontFamily != null
          ? base.textTheme.apply(fontFamily: fontFamily)
          : GoogleFonts.alexandriaTextTheme(base.textTheme))
      .apply(bodyColor: AppColors.ink, displayColor: AppColors.ink);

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
      titleTextStyle: text.titleLarge!.copyWith(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.ink),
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
      focusedBorder: border(AppColors.ink, 2),
      errorBorder: border(AppColors.danger, 1.5),
      focusedErrorBorder: border(AppColors.danger, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.ink,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.track,
        minimumSize: const Size.fromHeight(56),
        shape: pill,
        // Built from the text theme so button labels keep the app's typeface
        textStyle: text.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        foregroundColor: AppColors.ink,
        backgroundColor: Colors.white,
        side: const BorderSide(color: AppColors.field, width: 1.5),
        shape: pill,
        textStyle: text.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.ink,
        textStyle: text.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: AppColors.mint,
      side: BorderSide.none,
      shape: pill,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      labelStyle: text.labelLarge!.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: Colors.white,
        selectedBackgroundColor: AppColors.ink,
        selectedForegroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        side: const BorderSide(color: AppColors.line),
        shape: pill,
        minimumSize: const Size(0, 48),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.ink : AppColors.track),
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.mint : Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.ink, linearTrackColor: AppColors.track),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.ground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: AppColors.mint),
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
