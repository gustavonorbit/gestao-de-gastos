import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:educa_plus/core/navigation/unfocus_on_route_change_observer.dart';

import 'package:educa_plus/ui/screens/gastos/home_screen.dart';
import 'package:educa_plus/ui/screens/config/config_screen.dart';
import 'package:educa_plus/ui/screens/config/acessibilidade_screen.dart';
import 'package:educa_plus/ui/screens/config/lixeira_screen.dart';
import 'package:educa_plus/ui/screens/config/backup_screen.dart';
import 'package:educa_plus/app/feature_flags.dart';

/// Paleta verde institucional para "Gestão de Gastos".
///
/// Moderno, profundo e com energia, pensado para produto financeiro.
const _primary = Color(0xFF1B5E20); // Verde profundo institucional
const _primaryContainer = Color(0xFF2E7D32);
const _secondary = Color(0xFF43A047);
const _background = Color(0xFFF1F8F4);
const _surface = Color(0xFFFFFFFF);

ThemeData buildTheme() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: _primary,
    brightness: Brightness.light,
  ).copyWith(
    primary: _primary,
    primaryContainer: _primaryContainer,
    onPrimary: Colors.white,
    secondary: _secondary,
    onSecondary: Colors.white,
    surface: _surface,
    onSurface: const Color(0xFF0D1B1E),
    error: const Color(0xFFB3261E),
    onError: Colors.white,
  );

  final effectiveColorScheme = colorScheme;

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: effectiveColorScheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: effectiveColorScheme.primary,
      foregroundColor: effectiveColorScheme.onPrimary,
      elevation: 1,
      surfaceTintColor: Colors.transparent,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: effectiveColorScheme.primary,
        foregroundColor: effectiveColorScheme.onPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 2,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: effectiveColorScheme.primary,
      foregroundColor: effectiveColorScheme.onPrimary,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
  fillColor: effectiveColorScheme.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: effectiveColorScheme.primary.withOpacity(0.35)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: effectiveColorScheme.primary.withOpacity(0.25)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: effectiveColorScheme.primary.withOpacity(0.80), width: 2),
      ),
    ),
  );
}

GoRouter buildRouter() {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/configuracoes',
        builder: (context, state) => const ConfigScreen(),
        routes: () {
          final configRoutes = <GoRoute>[
            GoRoute(
              path: 'acessibilidade',
              builder: (context, state) => const AcessibilidadeScreen(),
            ),
            GoRoute(
              path: 'lixeira',
              builder: (context, state) => const LixeiraScreen(),
            ),
          ];

          if (isBackupEnabled) {
            configRoutes.add(
              GoRoute(
                path: 'backup',
                builder: (context, state) => const BackupScreen(),
              ),
            );
          }

          return configRoutes;
        }(),
      ),
    ],
    observers: [
      UnfocusOnRouteChangeObserver(),
    ],
  );
}
