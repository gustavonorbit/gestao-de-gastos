import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:educa_plus/app/providers.dart';
import 'package:educa_plus/providers/transactions_provider.dart';
import 'package:educa_plus/data/database.dart';

/// Chave usada na tabela `configuracoes` para a renda mensal.
const _kRendaMensal = 'renda_mensal';

/// Notifier assíncrono para a renda mensal do usuário.
///
/// Lê e persiste o valor na tabela `configuracoes` (key-value SQL).
class RendaNotifier extends AsyncNotifier<double> {
  @override
  Future<double> build() async {
    final db = ref.watch(dbProvider);
    final row = await (db.select(db.configuracoes)
          ..where((t) => t.chave.equals(_kRendaMensal)))
        .getSingleOrNull();
    final value = row == null ? 0.0 : (double.tryParse(row.valor) ?? 0.0);
    // ignore: avoid_print
    print('[PONTO-5 RENDA] RendaNotifier.build() => $value (row=$row)');
    return value;
  }

  Future<void> setRenda(double value) async {
    final db = ref.read(dbProvider);
    await db.into(db.configuracoes).insertOnConflictUpdate(
          ConfiguracoesCompanion(
            chave: const Value(_kRendaMensal),
            valor: Value(value.toString()),
          ),
        );
    // Update local state so dependents update immediately.
    state = AsyncData(value);

    // Ensure derived providers that use renda are recomputed. In normal
    // circumstances this isn't necessary (watching `rendaProvider` would
    // trigger recomputation), but calling invalidate here guarantees that
    // consumers relying on combined/memoized providers (summary) update
    // deterministically after a DB write.
    try {
      ref.invalidate(transactionsTotalIncomeProvider);
    } catch (_) {}
  }

  /// Remove the stored renda value from the DB (treat as absent -> 0.0).
  Future<void> removeRenda() async {
    final db = ref.read(dbProvider);
    await (db.delete(db.configuracoes)..where((t) => t.chave.equals(_kRendaMensal))).go();
    state = const AsyncData(0.0);
    try {
      ref.invalidate(transactionsTotalIncomeProvider);
    } catch (_) {}
  }
}

final rendaNotifierProvider =
    AsyncNotifierProvider<RendaNotifier, double>(RendaNotifier.new);

/// Valor da renda mensal para uso direto na UI.
final rendaProvider = Provider<double>((ref) {
  return ref.watch(rendaNotifierProvider).value ?? 0.0;
});
