import 'package:material_ui/material_ui.dart';

class AppColors {
  static const background = Color(0xff0b0b0c);
  static const surface = Color(0xff101013);
  static const raised = Color(0xff151519);
  static const raisedAlt = Color(0xff1a1a1f);
  static const text = Color(0xfff2f2f2);
  static const muted = Color(0xffa0a0a6);
  static const dim = Color(0xff707076);
  static const line = Color(0x14ffffff);
  static const lineStrong = Color(0x24ffffff);
  static const focus = Color(0x2affffff);
  static const playing = Color(0x0fffffff);
  static const paused = Color(0x08ffffff);
  static const error = Color(0xffff6b6b);
}

class AppSpacing {
  static const xs = 4.0,
      s = 8.0,
      m = 12.0,
      l = 16.0,
      edge = 20.0,
      xl = 24.0,
      xxl = 32.0;
}

class AppRadius {
  static const standard = BorderRadius.all(Radius.circular(4));
  static const small = BorderRadius.all(Radius.circular(2));
  static const top = BorderRadius.vertical(top: Radius.circular(4));
  static const shape = RoundedRectangleBorder(borderRadius: standard);
  static const compact = RoundedRectangleBorder(borderRadius: small);
}

const displayText = TextStyle(
  color: AppColors.text,
  fontSize: 30,
  height: 1.1,
  fontWeight: FontWeight.w700,
  letterSpacing: -.6,
);
const pageTitle = TextStyle(
  color: AppColors.text,
  fontSize: 22,
  fontWeight: FontWeight.w700,
);
const titleText = TextStyle(
  color: AppColors.text,
  fontSize: 15,
  height: 1.25,
  fontWeight: FontWeight.w600,
);
const bodyText = TextStyle(color: AppColors.text, fontSize: 14, height: 1.35);
const metaText = TextStyle(color: AppColors.muted, fontSize: 12, height: 1.3);
const sectionText = TextStyle(
  color: AppColors.muted,
  fontSize: 11,
  height: 1.2,
  letterSpacing: 1.1,
  fontWeight: FontWeight.w600,
);
const labelText = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
);
const dialogTitle = TextStyle(
  color: AppColors.text,
  fontSize: 20,
  fontWeight: FontWeight.w700,
);
const controlHeight = 44.0;
const searchActionStyle = ButtonStyle(
  side: WidgetStatePropertyAll(BorderSide(color: AppColors.lineStrong)),
  shape: WidgetStatePropertyAll(AppRadius.shape),
);
const inkOverlay = WidgetStateProperty<Color?>.fromMap({
  WidgetState.focused: AppColors.focus,
  WidgetState.pressed: AppColors.lineStrong,
  WidgetState.hovered: AppColors.playing,
  WidgetState.any: null,
});

AnimationStyle modalAnimation(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? AnimationStyle.noAnimation
    : const AnimationStyle(
        duration: Duration(milliseconds: 220),
        reverseDuration: Duration(milliseconds: 180),
      );

ThemeData buildTheme() {
  const border = OutlineInputBorder(
    borderRadius: AppRadius.standard,
    borderSide: BorderSide(color: AppColors.line),
  );
  const button = ButtonStyle(
    shape: WidgetStatePropertyAll(AppRadius.compact),
    minimumSize: WidgetStatePropertyAll(Size.square(controlHeight)),
    elevation: WidgetStatePropertyAll(0),
    shadowColor: WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
    overlayColor: inkOverlay,
    splashFactory: NoSplash.splashFactory,
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: WidgetStatePropertyAll(labelText),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
  );
  const scheme = ColorScheme.dark(
    primary: Colors.white,
    onPrimary: AppColors.background,
    primaryContainer: AppColors.raised,
    onPrimaryContainer: AppColors.text,
    secondary: Colors.white,
    secondaryContainer: AppColors.raisedAlt,
    onSecondaryContainer: AppColors.text,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    onSurfaceVariant: AppColors.muted,
    surfaceContainerHighest: AppColors.raised,
    outline: AppColors.muted,
    outlineVariant: AppColors.line,
    surfaceTint: Colors.transparent,
    shadow: Colors.transparent,
    error: AppColors.error,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    canvasColor: AppColors.surface,
    splashFactory: NoSplash.splashFactory,
    focusColor: AppColors.focus,
    hoverColor: AppColors.playing,
    dividerTheme: const DividerThemeData(
      color: AppColors.line,
      space: 1,
      thickness: 1,
    ),
    cardTheme: const CardThemeData(
      color: AppColors.raised,
      shape: AppRadius.shape,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.raised,
      shape: AppRadius.shape,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: dialogTitle,
      contentTextStyle: bodyText,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      elevation: 0,
      modalElevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.top),
      constraints: BoxConstraints(maxWidth: 640),
      showDragHandle: false,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.raised,
      contentTextStyle: bodyText,
      actionTextColor: Colors.white,
      elevation: 0,
      shape: AppRadius.shape,
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(
        side: const WidgetStatePropertyAll(
          BorderSide(color: AppColors.lineStrong),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: button),
    iconButtonTheme: IconButtonThemeData(
      style: button.copyWith(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: button.copyWith(
        shape: const WidgetStatePropertyAll(AppRadius.shape),
        side: const WidgetStatePropertyAll(BorderSide(color: AppColors.line)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: AppSpacing.s),
        ),
        backgroundColor: const WidgetStateProperty<Color?>.fromMap({
          WidgetState.selected: AppColors.raisedAlt,
          WidgetState.any: AppColors.surface,
        }),
        foregroundColor: const WidgetStateProperty<Color?>.fromMap({
          WidgetState.selected: AppColors.text,
          WidgetState.any: AppColors.muted,
        }),
      ),
    ),
    chipTheme: const ChipThemeData(
      shape: AppRadius.compact,
      side: BorderSide(color: AppColors.line),
      backgroundColor: AppColors.surface,
      selectedColor: AppColors.raisedAlt,
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      labelStyle: labelText,
      elevation: 0,
      pressElevation: 0,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      selectedShadowColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: AppColors.background,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.m,
      ),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: AppColors.muted),
      ),
      hintStyle: const TextStyle(color: AppColors.muted),
    ),
    searchBarTheme: const SearchBarThemeData(
      elevation: WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(AppColors.background),
      surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
      shadowColor: WidgetStatePropertyAll(Colors.transparent),
      shape: WidgetStatePropertyAll(AppRadius.shape),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      elevation: 0,
      indicatorShape: AppRadius.compact,
      backgroundColor: AppColors.surface,
      indicatorColor: AppColors.raisedAlt,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      elevation: 0,
      color: AppColors.raised,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.standard,
        side: BorderSide(color: AppColors.lineStrong),
      ),
    ),
    textTheme: const TextTheme(
      titleLarge: pageTitle,
      titleMedium: titleText,
      bodyMedium: bodyText,
      bodySmall: metaText,
      labelLarge: labelText,
    ),
  );
}
