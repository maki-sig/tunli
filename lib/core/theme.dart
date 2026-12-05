import 'package:material_ui/material_ui.dart';

class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.raised,
    required this.raisedAlt,
    required this.primary,
    required this.text,
    required this.muted,
    required this.line,
    required this.lineStrong,
    required this.progressTrack,
    required this.selection,
    required this.focus,
    required this.playing,
    required this.paused,
    required this.error,
  });

  final Color background;
  final Color surface;
  final Color raised;
  final Color raisedAlt;
  final Color primary;
  final Color text;
  final Color muted;
  final Color line;
  final Color lineStrong;
  final Color progressTrack;
  // The active navigation tint matches playing, the hover overlay.
  final Color selection;
  final Color focus;
  final Color playing;
  final Color paused;
  final Color error;

  static const dark = AppPalette(
    background: Color(0xff0b0b0c),
    surface: Color(0xff101013),
    raised: Color(0xff151519),
    raisedAlt: Color(0xff1a1a1f),
    primary: Color(0xffffffff),
    text: Color(0xfff2f2f2),
    muted: Color(0xffa0a0a6),
    line: Color(0x14ffffff),
    lineStrong: Color(0x24ffffff),
    progressTrack: Color(0x5cffffff),
    selection: Color(0x0fffffff),
    focus: Color(0x2affffff),
    playing: Color(0x0fffffff),
    paused: Color(0x08ffffff),
    error: Color(0xffff6b6b),
  );

  static const light = AppPalette(
    background: Color(0xfff6f6f7),
    surface: Color(0xffffffff),
    raised: Color(0xfff0f0f2),
    raisedAlt: Color(0xffe6e6ea),
    primary: Color(0xff111114),
    text: Color(0xff1a1a1d),
    muted: Color(0xff55555d),
    line: Color(0x24000000),
    lineStrong: Color(0x38000000),
    progressTrack: Color(0x73000000),
    selection: Color(0x12000000),
    focus: Color(0x39000000),
    playing: Color(0x12000000),
    paused: Color(0x08000000),
    error: Color(0xffa32022),
  );

  WidgetStateProperty<Color?> get inkOverlay => WidgetStateProperty.fromMap({
    WidgetState.focused: focus,
    WidgetState.pressed: lineStrong,
    WidgetState.hovered: playing,
    WidgetState.any: null,
  });

  ButtonStyle get destructiveTextButtonStyle =>
      TextButton.styleFrom(foregroundColor: error);

  ButtonStyle get destructiveIconButtonStyle =>
      searchActionStyle.merge(IconButton.styleFrom(foregroundColor: error));

  ButtonStyle get searchActionStyle => ButtonStyle(
    backgroundColor: WidgetStatePropertyAll(background),
    side: WidgetStatePropertyAll(BorderSide(color: lineStrong)),
    shape: const WidgetStatePropertyAll(AppRadius.shape),
  );

  WidgetStateProperty<Color?> get mutedButtonForeground =>
      WidgetStateProperty.fromMap({
        WidgetState.focused: text,
        WidgetState.hovered: text,
        WidgetState.any: muted,
      });

  @override
  AppPalette copyWith({
    Color? background,
    Color? surface,
    Color? raised,
    Color? raisedAlt,
    Color? primary,
    Color? text,
    Color? muted,
    Color? line,
    Color? lineStrong,
    Color? progressTrack,
    Color? selection,
    Color? focus,
    Color? playing,
    Color? paused,
    Color? error,
  }) => AppPalette(
    background: background ?? this.background,
    surface: surface ?? this.surface,
    raised: raised ?? this.raised,
    raisedAlt: raisedAlt ?? this.raisedAlt,
    primary: primary ?? this.primary,
    text: text ?? this.text,
    muted: muted ?? this.muted,
    line: line ?? this.line,
    lineStrong: lineStrong ?? this.lineStrong,
    progressTrack: progressTrack ?? this.progressTrack,
    selection: selection ?? this.selection,
    focus: focus ?? this.focus,
    playing: playing ?? this.playing,
    paused: paused ?? this.paused,
    error: error ?? this.error,
  );

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      raisedAlt: Color.lerp(raisedAlt, other.raisedAlt, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      line: Color.lerp(line, other.line, t)!,
      lineStrong: Color.lerp(lineStrong, other.lineStrong, t)!,
      progressTrack: Color.lerp(progressTrack, other.progressTrack, t)!,
      selection: Color.lerp(selection, other.selection, t)!,
      focus: Color.lerp(focus, other.focus, t)!,
      playing: Color.lerp(playing, other.playing, t)!,
      paused: Color.lerp(paused, other.paused, t)!,
      error: Color.lerp(error, other.error, t)!,
    );
  }
}

extension AppTheme on BuildContext {
  AppPalette get palette {
    final theme = Theme.of(this);
    return theme.extension<AppPalette>() ??
        (theme.brightness == Brightness.dark
            ? AppPalette.dark
            : AppPalette.light);
  }

  TextStyle get metaText => _metaText.copyWith(color: palette.muted);
  TextStyle get sectionText => _sectionText.copyWith(color: palette.muted);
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

const pageTitle = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);
const titleText = TextStyle(
  fontSize: 14,
  height: 1.25,
  fontWeight: FontWeight.w600,
);
final compactPlayerTitle = titleText.copyWith(fontSize: 16);
const bodyText = TextStyle(fontSize: 13, height: 1.35);
const _metaText = TextStyle(fontSize: 11, height: 1.3);
const _sectionText = TextStyle(
  fontSize: 10,
  height: 1.2,
  letterSpacing: 1.1,
  fontWeight: FontWeight.w600,
);
const labelText = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
);
const dialogTitle = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);
const controlHeight = 44.0;

const searchFieldDecoration = InputDecoration(
  constraints: BoxConstraints.tightFor(height: controlHeight),
  contentPadding: EdgeInsets.symmetric(horizontal: AppSpacing.m),
  prefixIconConstraints: BoxConstraints.tightFor(
    width: controlHeight,
    height: controlHeight,
  ),
  suffixIconConstraints: BoxConstraints.tightFor(
    width: controlHeight,
    height: controlHeight,
  ),
);

AnimationStyle modalAnimation(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? AnimationStyle.noAnimation
    : const AnimationStyle(
        duration: Duration(milliseconds: 220),
        reverseDuration: Duration(milliseconds: 180),
      );

ThemeData buildLightTheme() => _buildTheme(Brightness.light, AppPalette.light);

ThemeData buildDarkTheme() => _buildTheme(Brightness.dark, AppPalette.dark);

ThemeData _buildTheme(Brightness brightness, AppPalette palette) {
  final bodyStyle = bodyText.copyWith(color: palette.text);
  final metaStyle = _metaText.copyWith(color: palette.muted);
  final border = OutlineInputBorder(
    borderRadius: AppRadius.standard,
    borderSide: BorderSide(color: palette.line),
  );
  final button = const ButtonStyle(
    shape: WidgetStatePropertyAll(AppRadius.compact),
    minimumSize: WidgetStatePropertyAll(Size.square(controlHeight)),
    elevation: WidgetStatePropertyAll(0),
    shadowColor: WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
    splashFactory: NoSplash.splashFactory,
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: WidgetStatePropertyAll(labelText),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: AppSpacing.m),
    ),
  ).copyWith(overlayColor: palette.inkOverlay);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: palette.primary,
    onPrimary: palette.background,
    primaryContainer: palette.raised,
    onPrimaryContainer: palette.text,
    secondary: palette.primary,
    onSecondary: palette.background,
    secondaryContainer: palette.raisedAlt,
    onSecondaryContainer: palette.text,
    surface: palette.surface,
    onSurface: palette.text,
    onSurfaceVariant: palette.muted,
    surfaceContainerHighest: palette.raised,
    outline: palette.muted,
    outlineVariant: palette.line,
    surfaceTint: Colors.transparent,
    shadow: Colors.transparent,
    error: palette.error,
    onError: brightness == Brightness.dark ? palette.background : Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    extensions: [palette],
    scaffoldBackgroundColor: palette.background,
    canvasColor: palette.surface,
    splashFactory: NoSplash.splashFactory,
    focusColor: palette.focus,
    hoverColor: palette.playing,
    dividerTheme: DividerThemeData(color: palette.line, space: 1, thickness: 1),
    cardTheme: CardThemeData(
      color: palette.raised,
      shape: AppRadius.shape,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.raised,
      shape: AppRadius.shape,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: dialogTitle.copyWith(color: palette.text),
      contentTextStyle: bodyStyle,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      elevation: 0,
      modalElevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.top),
      constraints: const BoxConstraints(maxWidth: 640),
      showDragHandle: false,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.raised,
      contentTextStyle: bodyStyle,
      actionTextColor: palette.primary,
      elevation: 0,
      shape: AppRadius.shape,
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(
        side: WidgetStatePropertyAll(BorderSide(color: palette.lineStrong)),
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
        side: WidgetStatePropertyAll(BorderSide(color: palette.line)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: AppSpacing.s),
        ),
        backgroundColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.selected: palette.raisedAlt,
          WidgetState.any: palette.surface,
        }),
        foregroundColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.selected: palette.text,
          WidgetState.any: palette.muted,
        }),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: AppRadius.compact,
      side: BorderSide(color: palette.line),
      backgroundColor: palette.surface,
      selectedColor: palette.raisedAlt,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      labelPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      labelStyle: labelText.copyWith(color: palette.text),
      elevation: 0,
      pressElevation: 0,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      selectedShadowColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: palette.background,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.m,
      ),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: palette.muted),
      ),
      labelStyle: bodyText.copyWith(color: palette.muted),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
        final focused = states.contains(WidgetState.focused);
        final hasError = states.contains(WidgetState.error);
        // InputDecorator renders floating labels at 75% of this size.
        return TextStyle(
          fontSize: 14.5,
          fontWeight: focused ? FontWeight.w500 : FontWeight.w400,
          letterSpacing: .2,
          color: hasError
              ? palette.error
              : (focused ? palette.text : palette.muted),
        );
      }),
      hintStyle: bodyText.copyWith(color: palette.muted),
      errorStyle: metaStyle.copyWith(color: palette.error),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(textStyle: bodyStyle),
    listTileTheme: ListTileThemeData(
      titleTextStyle: bodyStyle,
      subtitleTextStyle: metaStyle,
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 2,
      inactiveTrackColor: palette.muted,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      tickMarkShape: SliderTickMarkShape.noTickMark,
    ),
    radioTheme: const RadioThemeData(
      materialTapTargetSize: MaterialTapTargetSize.padded,
    ),
    switchTheme: const SwitchThemeData(
      materialTapTargetSize: MaterialTapTargetSize.padded,
    ),
    searchBarTheme: SearchBarThemeData(
      elevation: WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(palette.background),
      surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
      shadowColor: WidgetStatePropertyAll(Colors.transparent),
      shape: WidgetStatePropertyAll(AppRadius.shape),
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      indicatorShape: AppRadius.compact,
      backgroundColor: palette.surface,
      indicatorColor: palette.raisedAlt,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      elevation: 0,
      color: palette.raised,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.standard,
        side: BorderSide(color: palette.lineStrong),
      ),
    ),
    textTheme: TextTheme(
      titleLarge: pageTitle.copyWith(color: palette.text),
      titleMedium: titleText.copyWith(color: palette.text),
      bodyLarge: bodyStyle,
      bodyMedium: bodyStyle,
      bodySmall: metaStyle,
      labelLarge: labelText,
    ),
  );
}
