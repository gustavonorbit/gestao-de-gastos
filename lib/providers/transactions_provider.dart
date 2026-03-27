import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:educa_plus/app/providers.dart';
import 'package:educa_plus/domain/transactions/transaction.dart' as domain;
import 'package:educa_plus/providers/renda_provider.dart';

/// Notifier assíncrono que gerencia a lista de lançamentos financeiros.
///
/// O estado é `AsyncValue<List<Transaction>>`:
///   • `AsyncLoading` enquanto lê do banco pela primeira vez
///   • `AsyncData` com a lista após carregamento
///   • `AsyncError` se houver falha
class TransactionsNotifier
    extends AsyncNotifier<List<domain.Transaction>> {
  @override
  Future<List<domain.Transaction>> build() async {
    try {
      final repo = ref.watch(transactionRepositoryProvider);
      final list = await repo.getAll();
      // ignore: avoid_print
      print('[PONTO-5 TXN] TransactionsNotifier.build() carregou ${list.length} lançamentos ativos');
      if (list.isNotEmpty) {
        final first = list.first;
        // ignore: avoid_print
        print('[PONTO-5 TXN]   primeiro: id=${first.id} desc=${first.descricao} valor=${first.valor}');
      }
      return list;
    } catch (e, st) {
      // ignore: avoid_print
      print('[TXN NOTIFIER ERROR] build() falhou: $e');
      // ignore: avoid_print
      print('[TXN NOTIFIER ERROR] stacktrace: $st');
      // To avoid leaving the UI in a silent loading state, return an
      // empty list as a safe fallback. The repository also implements
      // its own fallback for the missing `parcelas_progress` table,
      // so in most cases the notifier won't hit this branch.
      return <domain.Transaction>[];
    }
  }

  Future<void> addTransaction(domain.Transaction t) async {
    final repo = ref.read(transactionRepositoryProvider);
    await repo.upsert(t);
    state = AsyncData(await repo.getAll());
  }

  Future<void> updateTransaction(domain.Transaction t) async {
    final repo = ref.read(transactionRepositoryProvider);
    await repo.upsert(t);
    state = AsyncData(await repo.getAll());
  }

  Future<void> removeTransaction(int id) async {
    final repo = ref.read(transactionRepositoryProvider);
    await repo.softDelete(id);
    state = AsyncData(await repo.getAll());
    // Cross-invalidate lixeira so it picks up the newly trashed item.
    ref.invalidate(deletedTransactionsNotifierProvider);
  }

  /// Alterna fixação (pin/unpin) de um lançamento.
  Future<void> togglePin(domain.Transaction t) async {
    final repo = ref.read(transactionRepositoryProvider);
    final nowPinned = !t.isPinned;
    final updated = domain.Transaction(
      id: t.id,
      descricao: t.descricao,
      valor: t.valor,
      isReceita: t.isReceita,
      data: t.data,
      categoria: t.categoria,
      observacao: t.observacao,
      installmentCount: t.installmentCount,
      isPinned: nowPinned,
      pinnedAt: nowPinned ? DateTime.now() : null,
      createdAt: t.createdAt,
      updatedAt: t.updatedAt,
    );
    await repo.upsert(updated);
    state = AsyncData(await repo.getAll());
  }

  /// Marca a parcela atual como paga e atualiza a lista.
  Future<void> payInstallment(int id) async {
    final repo = ref.read(transactionRepositoryProvider);
    await repo.markInstallmentPaid(id);
    state = AsyncData(await repo.getAll());
  }
}

/// Notifier for deleted transactions (lixeira)
class DeletedTransactionsNotifier extends AsyncNotifier<List<domain.Transaction>> {
  @override
  Future<List<domain.Transaction>> build() {
    return ref.watch(transactionRepositoryProvider).getAllDeleted();
  }

  Future<void> hardDelete(int id) async {
    final repo = ref.read(transactionRepositoryProvider);
    await repo.delete(id);
    state = AsyncData(await repo.getAllDeleted());
  }

  Future<void> restore(int id) async {
    final repo = ref.read(transactionRepositoryProvider);
    await repo.restore(id);
    state = AsyncData(await repo.getAllDeleted());
    // Cross-invalidate active list so it picks up the restored item.
    ref.invalidate(transactionsNotifierProvider);
  }
}

final deletedTransactionsNotifierProvider = AsyncNotifierProvider<DeletedTransactionsNotifier, List<domain.Transaction>>(DeletedTransactionsNotifier.new);

final transactionsNotifierProvider = AsyncNotifierProvider<
    TransactionsNotifier, List<domain.Transaction>>(
  TransactionsNotifier.new,
);

/// Lista imutável de lançamentos para a UI.
final transactionsProvider = Provider<List<domain.Transaction>>((ref) {
  return ref.watch(transactionsNotifierProvider).value ?? [];
});

/// Soma total de gastos (lançamentos não-receita).
final transactionsTotalExpenseProvider = Provider<double>((ref) {
  final list = ref.watch(transactionsProvider);
  return list.where((t) => !t.isReceita).fold(0.0, (p, t) => p + t.valor);
});

DateTime _monthKey(DateTime d) => DateTime(d.year, d.month);

DateTime _addMonths(DateTime d, int months) {
  final y = d.year + ((d.month - 1 + months) ~/ 12);
  final m = ((d.month - 1 + months) % 12) + 1;
  final day = d.day;
  final lastDayOfMonth = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, day <= lastDayOfMonth ? day : lastDayOfMonth);
}

bool _installmentAppliesToMonth(domain.Transaction t, DateTime month) {
  if (t.installmentCount <= 1) {
    return _monthKey(t.data) == _monthKey(month);
  }
  final targetY = month.year;
  final targetM = month.month;
  for (var i = 0; i < t.installmentCount; i++) {
    final inst = _addMonths(t.data, i);
    if (inst.year == targetY && inst.month == targetM) return true;
  }
  return false;
}

/// Total de despesas para um mês específico (considera apenas parcela do mês).
final transactionsTotalExpenseForMonthProvider =
    Provider.family<double, DateTime>((ref, month) {
  final list = ref.watch(transactionsProvider);
  double sum = 0.0;
  for (final t in list.where((t) => !t.isReceita)) {
    if (_installmentAppliesToMonth(t, month)) {
      if (t.installmentCount <= 1) {
        sum += t.valor;
      } else {
        sum += t.valor / t.installmentCount;
      }
    }
  }
  return sum;
});

/// Renda = valor de Configurações + soma das entradas (isReceita).
final transactionsTotalIncomeProvider = Provider<double>((ref) {
  final renda = ref.watch(rendaProvider);
  final entradas = ref.watch(transactionsProvider)
      .where((t) => t.isReceita)
      .fold(0.0, (p, t) => p + t.valor);
  return renda + entradas;
});

/// Total de receitas para um mês específico (considera apenas parcela do mês)
final transactionsTotalIncomeForMonthProvider =
    Provider.family<double, DateTime>((ref, month) {
  final renda = ref.watch(rendaProvider);
  // renda é mensal: include it for every month
  double sum = renda;
  final list = ref.watch(transactionsProvider);
  for (final t in list.where((t) => t.isReceita)) {
    if (_installmentAppliesToMonth(t, month)) {
      if (t.installmentCount <= 1) {
        sum += t.valor;
      } else {
        sum += t.valor / t.installmentCount;
      }
    }
  }
  return sum;
});

/// Gasto Mensal: quanto o mês especificado está comprometido.
/// Soma despesas à vista do mês + parcela do mês dos parcelados,
/// excluindo parcelas já pagas.
final gastoMensalProvider = Provider.family<double, DateTime>((ref, month) {
  final list = ref.watch(transactionsProvider);
  double sum = 0.0;
  for (final t in list.where((t) => !t.isReceita)) {
    if (t.installmentCount <= 1) {
      // à vista: include if in same month and not paid
      if (_monthKey(t.data) == _monthKey(month) && (t.paidInstallmentsCount < 1)) {
        sum += t.valor;
      }
    } else {
      // parcelado: check which installment index maps to the month
      for (var i = 0; i < t.installmentCount; i++) {
        final inst = _addMonths(t.data, i);
        if (inst.year == month.year && inst.month == month.month) {
          // installment index i corresponds to this month
          // if this installment is not yet paid (i >= paidInstallmentsCount)
          if (i >= t.paidInstallmentsCount) {
            sum += t.valor / t.installmentCount;
          }
          break;
        }
      }
    }
  }
  return sum;
});

/// Total de dívida em aberto (somatório do valor restante a pagar em todas
/// as saídas). Considera parcelas já pagas via `paidInstallmentsCount`.
final totalOpenDebtProvider = Provider<double>((ref) {
  final list = ref.watch(transactionsProvider);
  double sum = 0.0;
  for (final t in list.where((t) => !t.isReceita)) {
    final total = t.installmentCount;
    final paid = t.paidInstallmentsCount;
    if (total <= 1) {
      // à vista: se não marcado como pago, conta o valor inteiro
      if (paid < 1) sum += t.valor;
    } else {
      final per = t.valor / total;
      final remaining = (total - paid) > 0 ? (total - paid) : 0;
      sum += per * remaining;
    }
  }
  return sum;
});

/// Projeção de dívida por mês para os próximos N meses (inclui mês atual).
/// Retorna um mapa onde a chave é o DateTime truncado para ano/mês.
final futureDebtProjectionProvider =
    Provider.family<Map<DateTime, double>, int>((ref, monthsAhead) {
  final list = ref.watch(transactionsProvider);
  final now = DateTime.now();
  final startMonth = DateTime(now.year, now.month);
  final Map<DateTime, double> map = {};
  for (var i = 0; i < monthsAhead; i++) {
    map[DateTime(startMonth.year, startMonth.month + i)] = 0.0;
  }

  for (final t in list.where((t) => !t.isReceita)) {
    final total = t.installmentCount;
    final paid = t.paidInstallmentsCount;
    if (total <= 1) {
      final instMonth = DateTime(t.data.year, t.data.month);
      final monthsDiff = (instMonth.year - startMonth.year) * 12 + (instMonth.month - startMonth.month);
      final key = monthsDiff < 0 ? startMonth : instMonth;
      if (monthsDiff >= 0 && monthsDiff < monthsAhead) {
        map[instMonth] = (map[instMonth] ?? 0.0) + t.valor;
      } else if (monthsDiff < 0) {
        // overdue à vista: count into current month
        map[startMonth] = (map[startMonth] ?? 0.0) + t.valor;
      }
    } else {
      final per = t.valor / total;
      for (var k = paid; k < total; k++) {
        final inst = _addMonths(t.data, k);
        final monthsDiff = (inst.year - startMonth.year) * 12 + (inst.month - startMonth.month);
        if (monthsDiff >= 0 && monthsDiff < monthsAhead) {
          final key = DateTime(inst.year, inst.month);
          map[key] = (map[key] ?? 0.0) + per;
        }
      }
    }
  }

  return map;
});
