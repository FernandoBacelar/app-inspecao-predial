import 'package:flutter/material.dart';

/// Identidade visual do app.
class Cores {
  static const marinho = Color(0xFF12355B);
  static const marinhoClaro = Color(0xFF1E5C8C);
  static const ambar = Color(0xFFF2A541);
  static const fundo = Color(0xFFF3F6FA);
  static const verde = Color(0xFF2E9D5B);
  static const vermelho = Color(0xFFD64545);
  static const cinza = Color(0xFF8A96A8);
  static const roxo = Color(0xFF7E57C2); // IA

  static const gradiente = LinearGradient(
    colors: [marinho, marinhoClaro],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static Color criticidade(String c) => switch (c) {
        'Mínima' => verde,
        'Média' => ambar,
        'Crítica' => vermelho,
        _ => cinza,
      };
}

ThemeData temaApp(Brightness brilho) {
  final escuro = brilho == Brightness.dark;
  final cs = ColorScheme.fromSeed(
    seedColor: Cores.marinho,
    brightness: brilho,
    primary: escuro ? const Color(0xFF8FBCEB) : Cores.marinho,
    secondary: Cores.ambar,
    surface: escuro ? const Color(0xFF111821) : Colors.white,
  );
  final base = ThemeData(colorScheme: cs, useMaterial3: true, brightness: brilho);
  final texto = base.textTheme.copyWith(
    headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
    titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.2),
  );
  return base.copyWith(
    scaffoldBackgroundColor: escuro ? const Color(0xFF0B1118) : Cores.fundo,
    textTheme: texto,
    appBarTheme: const AppBarTheme(
      backgroundColor: Cores.marinho,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: escuro ? Colors.white10 : const Color(0xFFE3E8EF)),
      ),
      margin: EdgeInsets.zero,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: Cores.ambar,
      foregroundColor: Color(0xFF2B1A00),
      elevation: 3,
      extendedTextStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      shape: StadiumBorder(),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: escuro ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF7F9FC),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: escuro ? Colors.white12 : const Color(0xFFD9E0EA)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      labelStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: ZoomPageTransitionsBuilder(),
    }),
  );
}
