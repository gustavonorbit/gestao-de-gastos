import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:educa_plus/data/database.dart';
import 'package:educa_plus/data/repositories/lancamento_repository_impl.dart';
import 'package:educa_plus/domain/transactions/transaction_repository.dart';

export 'package:educa_plus/app/accessibility.dart';
export 'package:educa_plus/app/text_scale.dart';

/// Providers bootstrap for Gestão de Gastos.
///
/// App-level providers are declared here.
/// Screen/feature-specific providers live in lib/providers/.

/// Contador incrementado após um restore de backup bem-sucedido.
///
/// [EducaApp] observa este provider e envolve [MaterialApp.router] em um
/// [KeyedSubtree]. Quando o valor muda, o Flutter descarta toda a árvore
/// de widgets e reconstrói do zero — rotas, controllers, refs — garantindo
/// que nenhuma referência ao banco antigo sobreviva.
class _AppRestartKeyNotifier extends Notifier<int> {
  @override
  int build() => 0;

  /// Incrementa o contador, forçando rebuild completo do widget-tree.
  void increment() => state++;
}

final appRestartKeyProvider =
    NotifierProvider<_AppRestartKeyNotifier, int>(_AppRestartKeyNotifier.new);

/// Singleton [AppDatabase]. Fecha o DB ao dispor do ProviderScope.
final dbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() {
    // Guard: durante um restore de backup o banco é fechado manualmente
    // ANTES da invalidação do provider. Quando onDispose dispara, close()
    // seria chamado uma segunda vez — no sqlite3 isso lança StateError.
    //
    // IMPORTANTE: close() pode lançar SINCRONAMENTE se o DB já estiver
    // fechado (antes de devolver um Future). Nesse caso .catchError nunca
    // é alcançado.  O try/catch externo garante captura de exceção síncrona
    // e o .catchError interno cobre o caso assíncrono.
    try {
      db.close().catchError((e, st) {
        // ignore: avoid_print
        print('[DB onDispose] async close error: $e');
        // ignore: avoid_print
        print(st.toString());
      });
    } catch (e, st) {
      // ignore: avoid_print
      print('[DB onDispose] sync close error: $e');
      // ignore: avoid_print
      print(st.toString());
    }
  });
  return db;
});

/// Repository de lançamentos financeiros (Drift SQL).
///
/// Usa [ref.watch] para que a invalidação de [dbProvider] (ex.: após restaurar
/// backup) recrie automaticamente o repository com a nova instância do banco.
final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return LancamentoRepositoryImpl(ref.watch(dbProvider));
});
