import 'package:material_ui/material_ui.dart';

class AppColors {
  static const background = Color(0xff0b0b0c);
  static const surface = Color(0xff101014);
  static const raised = Color(0xff16161a);
  static const text = Color(0xf0ffffff);
  static const muted = Color(0x94ffffff);
  static const dim = Color(0x61ffffff);
  static const line = Color(0x1affffff);
  static const playing = Color(0x0fffffff);
  static const paused = Color(0x0affffff);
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
  fontSize: 28,
  height: 1.15,
  fontWeight: FontWeight.w700,
  letterSpacing: -.5,
);
const titleText = TextStyle(
  color: AppColors.text,
  fontSize: 15,
  height: 1.2,
  fontWeight: FontWeight.w600,
);
const metaText = TextStyle(color: AppColors.muted, fontSize: 12, height: 1.2);
const sectionText = TextStyle(
  color: AppColors.muted,
  fontSize: 11,
  height: 1.2,
  letterSpacing: 1.2,
  fontWeight: FontWeight.w600,
);

ThemeData buildTheme() {
  const border = OutlineInputBorder(
    borderRadius: AppRadius.standard,
    borderSide: BorderSide(color: AppColors.line),
  );
  final overlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.focused)) return const Color(0x26ffffff);
    if (states.contains(WidgetState.pressed)) return const Color(0x20ffffff);
    if (states.contains(WidgetState.hovered)) return AppColors.playing;
    return null;
  });
  final button = ButtonStyle(
    shape: const WidgetStatePropertyAll(AppRadius.compact),
    minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
    elevation: const WidgetStatePropertyAll(0),
    shadowColor: const WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    overlayColor: overlay,
    splashFactory: NoSplash.splashFactory,
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: AppSpacing.m),
    ),
  );
  const scheme = ColorScheme.dark(
    primary: Colors.white,
    onPrimary: AppColors.background,
    primaryContainer: AppColors.raised,
    onPrimaryContainer: AppColors.text,
    secondary: Colors.white,
    secondaryContainer: AppColors.raised,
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
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      elevation: 0,
      modalElevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.top),
      constraints: BoxConstraints(maxWidth: 640),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.raised,
      contentTextStyle: TextStyle(color: AppColors.text),
      actionTextColor: Colors.white,
      elevation: 0,
      shape: AppRadius.shape,
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(
        side: const WidgetStatePropertyAll(BorderSide(color: AppColors.line)),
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
      ),
    ),
    chipTheme: const ChipThemeData(
      shape: AppRadius.compact,
      side: BorderSide(color: AppColors.line),
      backgroundColor: AppColors.surface,
      selectedColor: AppColors.raised,
      elevation: 0,
      pressElevation: 0,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      selectedShadowColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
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
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      elevation: 0,
      color: AppColors.raised,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      shape: AppRadius.shape,
    ),
    textTheme: const TextTheme(
      titleLarge: TextStyle(
        color: AppColors.text,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: titleText,
      bodyMedium: TextStyle(color: AppColors.text, fontSize: 14),
      bodySmall: metaText,
    ),
  );
}
