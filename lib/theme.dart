import 'package:flutter/material.dart';

/// DentPass "Paper": warm paper pages, white cards, soft blush panels, one deep plum for
/// everything you can press, and a lime marker that highlights the one word that matters.
class AppColors {
  static const ground = Color(0xFFFCF9F6); // page background: warm paper
  static const studio = Color(0xFFF4EDF0); // quiet panels
  static const ink = Color(0xFF241B22); // text
  static const body = Color(0xFF4F4650);
  static const muted = Color(0xFF7A6F78);
  static const line = Color(0xFFECE4E8);
  static const field = Color(0xFFDCD2D8);
  static const track = Color(0xFFEEE7EA);

  /// Deep plum: buttons, the open tab, selected things, dark cards.
  static const plum = Color(0xFF5A3A54);
  static const plumDeep = Color(0xFF452B40);

  /// Soft blush: panels, the open tab's background, chips.
  static const blush = Color(0xFFF5EEF2);

  /// The lime marker: behind one word of a headline, and small highlights on plum. Ink text on it.
  static const lime = Color(0xFFD6EE7B);
  static const limeTint = Color(0xFFF2F8D8);

  /// Good news (accepted, paid, checked in).
  static const nile = Color(0xFF2F7D5B);
  static const nileTint = Color(0xFFE3F2EA);
  static const blue = Color(0xFF3B4FA8);
  static const blueTint = Color(0xFFE5E9FA);
  static const amber = Color(0xFF8A5A00);
  static const amberTint = Color(0xFFFFF0CC);
  static const danger = Color(0xFFB3261E);
  static const dangerTint = Color(0xFFFBE3E1);
}

/// Soft shadow used under floating cards and buttons.
const softShadow = [BoxShadow(color: Color(0x14452B40), blurRadius: 28, offset: Offset(0, 10))];
const lightShadow = [BoxShadow(color: Color(0x0F452B40), blurRadius: 16, offset: Offset(0, 4))];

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
      seedColor: AppColors.plum,
      primary: AppColors.plum,
      onPrimary: Colors.white,
      secondary: AppColors.lime,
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
      border: border(AppColors.field, 1.3),
      enabledBorder: border(AppColors.field, 1.3),
      focusedBorder: border(AppColors.plum, 2),
      errorBorder: border(AppColors.danger, 1.5),
      focusedErrorBorder: border(AppColors.danger, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.plum,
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
        side: const BorderSide(color: AppColors.plum, width: 1.3),
        shape: pill,
        textStyle: text.labelLarge!.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.plum,
        textStyle: text.labelLarge!.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: AppColors.plum,
      checkmarkColor: Colors.white,
      side: const BorderSide(color: AppColors.field),
      shape: pill,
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
        selectedBackgroundColor: AppColors.plum,
        selectedForegroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        side: const BorderSide(color: AppColors.line),
        shape: pill,
        minimumSize: const Size(0, 48),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.plum : AppColors.track),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.plum, linearTrackColor: AppColors.track),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: AppColors.blush),
    cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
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
