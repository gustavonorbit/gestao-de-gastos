import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:educa_plus/app/router.dart';
import 'package:educa_plus/app/providers.dart'
    show appRestartKeyProvider, appTextScaleProvider;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  runApp(const ProviderScope(child: EducaApp()));
}

class EducaApp extends ConsumerWidget {
  const EducaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Restart key — incrementado após um restore de backup bem-sucedido.
    // O KeyedSubtree força o Flutter a descartar toda a sub-árvore
    // (rotas, controllers, refs) e reconstruir do zero, garantindo que
    // nenhuma referência ao banco antigo sobreviva.
    final restartKey = ref.watch(appRestartKeyProvider);

    // Global text scale (1.0, 1.1, 1.2)
    final double scale = ref.watch(appTextScaleProvider);

    return KeyedSubtree(
      key: ValueKey(restartKey),
      child: MaterialApp.router(
        title: 'Gestão de Gastos',
        theme: buildTheme(),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale('pt', 'BR'),
          Locale('en'),
        ],
        routerConfig: buildRouter(),
        builder: (context, child) {
          final data = MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale));
          return MediaQuery(
              data: data, child: child ?? const SizedBox.shrink());
        },
      ),
    );
  }
}
