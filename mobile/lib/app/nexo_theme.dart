import 'package:flutter/material.dart';

abstract final class NexoTheme {
  static const background = Color(0xff081319);
  static const surface = Color(0xff102228);
  static const surfaceRaised = Color(0xff19343a);
  static const border = Color(0xff2b4649);
  static const amber = Color(0xffffc857);
  static const amberSoft = Color(0xffffe09a);
  static const foreground = Color(0xfff7f5ed);
  static const muted = Color(0xffb9cccb);
  static const success = Color(0xff70e2ae);
  static const danger = Color(0xffff746d);
  static const information = Color(0xff9cdbdd);
  static const radiusSmall = 12.0;
  static const radius = 16.0;
  static const radiusLarge = 24.0;

  static ThemeData get data {
    final scheme = const ColorScheme.dark(
      primary: amber,
      onPrimary: background,
      secondary: information,
      onSecondary: background,
      surface: surface,
      onSurface: foreground,
      error: danger,
      onError: background,
      outline: border,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Vazirmatn',
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      textTheme: ThemeData.dark()
          .textTheme
          .copyWith(
            bodyLarge: const TextStyle(fontSize: 16, height: 1.65),
            bodyMedium: const TextStyle(fontSize: 14, height: 1.6),
            titleLarge: const TextStyle(
                fontSize: 20, height: 1.45, fontWeight: FontWeight.w700),
            headlineSmall: const TextStyle(
                fontSize: 26, height: 1.35, fontWeight: FontWeight.w700),
          )
          .apply(
            fontFamily: 'Vazirmatn',
            bodyColor: foreground,
            displayColor: foreground,
          ),
      appBarTheme: const AppBarTheme(
          backgroundColor: background,
          foregroundColor: foreground,
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          titleTextStyle: TextStyle(
              fontFamily: 'Vazirmatn', fontSize: 20, fontWeight: FontWeight.w700)),
      cardTheme: CardThemeData(
          color: surface,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: const BorderSide(color: border))),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              backgroundColor: amber,
              foregroundColor: background,
              minimumSize: const Size(48, 52),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              textStyle:
                  const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 16,
                      fontWeight: FontWeight.w700),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(radius)))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              foregroundColor: foreground,
              minimumSize: const Size(48, 48),
              side: const BorderSide(color: border),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(radius)))),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
              foregroundColor: amberSoft,
              minimumSize: const Size(48, 48),
              textStyle:
                  const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontWeight: FontWeight.w700,
                      fontSize: 15))),
      inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: background.withValues(alpha: .75),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          border:
              OutlineInputBorder(borderRadius: BorderRadius.circular(radius)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(radius),
              borderSide: const BorderSide(color: border))),
      snackBarTheme: SnackBarThemeData(
          backgroundColor: surfaceRaised,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSmall))),
      dialogTheme: DialogThemeData(
          backgroundColor: surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusLarge))),
      dividerColor: border,
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: amber),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: amber.withValues(alpha: .18),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              color: states.contains(WidgetState.selected) ? amberSoft : muted,
              fontSize: 12,
              fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            )),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected) ? amber : muted,
              size: 23,
            )),
      ),
    );
  }
}

class NexoNotice extends StatelessWidget {
  const NexoNotice(this.message,
      {this.icon = Icons.info_outline,
      this.color = NexoTheme.information,
      super.key});
  final String message;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
      liveRegion: true,
      child: Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: NexoTheme.surface,
              border: Border.all(color: color),
              borderRadius: BorderRadius.circular(NexoTheme.radius)),
          child: Row(
              textDirection: Directionality.of(context),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(message, style: const TextStyle(height: 1.6))),
              ])));
}
