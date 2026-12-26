import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'tokens.dart';

ThemeData khataLightTheme() => khataTheme(Brightness.light);
ThemeData khataDarkTheme() => khataTheme(Brightness.dark);
ThemeData khataTheme(Brightness brightness) {
  final p = KhataPalette(dark: brightness == Brightness.dark);
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTokens.radius),
  );
  final overlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: p.dark ? Brightness.light : Brightness.dark,
    systemNavigationBarColor: p.surface,
    systemNavigationBarIconBrightness: p.dark
        ? Brightness.light
        : Brightness.dark,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: AppTokens.primary,
          brightness: brightness,
        ).copyWith(
          primary: p.violet,
          onPrimary: p.dark ? AppTokens.primaryDeep : VisualTokens.onHero,
          surface: p.surface,
          onSurface: p.ink,
          error: p.error,
          secondary: p.violet,
          outline: p.border,
          surfaceTint: Colors.transparent,
        ),
    extensions: [p],
    scaffoldBackgroundColor: p.canvas,
    fontFamily: AppTokens.fontFamily,
    textTheme: TextTheme(
      headlineLarge: TextStyle(
        fontSize: AppTokens.heroAmount,
        fontWeight: AppTokens.weightMedium,
      ),
      headlineMedium: TextStyle(
        fontSize: AppTokens.heroAmount,
        fontWeight: AppTokens.weightMedium,
      ),
      headlineSmall: TextStyle(
        fontSize: AppTokens.title,
        fontWeight: AppTokens.weightMedium,
      ),
      titleLarge: TextStyle(
        fontSize: AppTokens.title,
        fontWeight: AppTokens.weightMedium,
      ),
      titleMedium: TextStyle(
        fontSize: AppTokens.listAmount,
        fontWeight: AppTokens.weightMedium,
      ),
      titleSmall: TextStyle(
        fontSize: AppTokens.body,
        fontWeight: AppTokens.weightMedium,
      ),
      bodyLarge: TextStyle(
        fontSize: AppTokens.body,
        height: 1.45,
        fontWeight: AppTokens.weightRegular,
      ),
      bodyMedium: TextStyle(
        fontSize: AppTokens.body,
        height: 1.45,
        fontWeight: AppTokens.weightRegular,
      ),
      bodySmall: TextStyle(
        fontSize: AppTokens.caption,
        height: 1.4,
        color: p.grey,
      ),
    ).apply(bodyColor: p.ink, displayColor: p.ink),
    iconTheme: IconThemeData(color: p.violet, size: 24),
    appBarTheme: AppBarTheme(
      backgroundColor: p.surface,
      foregroundColor: p.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: AppTokens.appBar,
      titleTextStyle: TextStyle(
        color: p.ink,
        fontFamily: AppTokens.fontFamily,
        fontSize: AppTokens.title,
        fontWeight: AppTokens.weightMedium,
      ),
      systemOverlayStyle: overlay,
    ),
    dividerTheme: DividerThemeData(
      color: p.divider,
      thickness: 1,
      space: AppTokens.sectionGap,
      indent: 0,
      endIndent: 0,
    ),
    dividerColor: p.divider,
    cardTheme: CardThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: shape.copyWith(side: BorderSide(color: p.border)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.canvas,
      isDense: true,
      floatingLabelBehavior: FloatingLabelBehavior.auto,
      contentPadding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppTokens.gap,
        vertical: AppTokens.gap,
      ),
      constraints: const BoxConstraints(minHeight: AppTokens.input),
      labelStyle: TextStyle(color: p.grey, fontSize: AppTokens.body),
      hintStyle: TextStyle(color: p.grey, fontSize: AppTokens.body),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        borderSide: BorderSide(color: p.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        borderSide: BorderSide(color: p.violet, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(AppTokens.touch, AppTokens.touch),
        backgroundColor: AppTokens.primary,
        foregroundColor: VisualTokens.onHero,
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: AppTokens.gap,
          vertical: 14,
        ),
        textStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontSize: AppTokens.body,
          fontWeight: AppTokens.weightMedium,
        ),
        elevation: 0,
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(AppTokens.touch, AppTokens.touch),
        foregroundColor: p.violet,
        side: BorderSide(color: p.violet),
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: AppTokens.gap,
          vertical: 14,
        ),
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(AppTokens.touch, AppTokens.touch),
        textStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontSize: AppTokens.body,
          fontWeight: AppTokens.weightMedium,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      minVerticalPadding: AppTokens.innerGap,
      contentPadding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppTokens.gap,
      ),
      iconColor: p.violet,
      textColor: p.ink,
      subtitleTextStyle: TextStyle(
        fontFamily: AppTokens.fontFamily,
        color: p.grey,
        fontSize: AppTokens.caption,
        height: 1.4,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: shape,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radius),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: shape,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.info,
      height: AppTokens.navigation,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: AppTokens.caption,
          fontWeight: s.contains(WidgetState.selected)
              ? AppTokens.weightMedium
              : AppTokens.weightRegular,
          color: s.contains(WidgetState.selected) ? p.violet : p.grey,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 24,
          color: s.contains(WidgetState.selected) ? p.violet : p.grey,
        ),
      ),
    ),
  );
}
