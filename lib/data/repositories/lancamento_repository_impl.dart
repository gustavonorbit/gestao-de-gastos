import 'package:drift/drift.dart';
import 'package:educa_plus/data/database.dart';
import 'package:educa_plus/domain/transactions/transaction.dart' as domain;
import 'package:educa_plus/domain/transactions/transaction_repository.dart';

/// Implementação SQL (Drift) do [TransactionRepository].
class LancamentoRepositoryImpl implements TransactionRepository {
  final AppDatabase _db;

  LancamentoRepositoryImpl(this._db);

  // ---------------------------------------------------------------------------
  // Mappers
  // ---------------------------------------------------------------------------

  domain.Transaction _toDomain(Lancamento row) {
    return domain.Transaction(
      id: row.id,
      descricao: row.descricao,
      valor: row.valor,
      isReceita: row.isReceita,
      data: row.data,
      categoria: row.categoria,
      observacao: row.observacao,
      installmentCount: row.installmentCount,
      isPinned: row.isPinned,
      pinnedAt: row.pinnedAt,
      deletedAt: row.deletedAt,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  LancamentosCompanion _toCompanion(domain.Transaction t) {
    final now = DateTime.now();
    return LancamentosCompanion(
      id: t.id == null ? const Value.absent() : Value(t.id!),
      descricao: Value(t.descricao),
      valor: Value(t.valor),
      isReceita: Value(t.isReceita),
      data: Value(t.data),
      categoria: Value(t.categoria),
      observacao: Value(t.observacao),
      installmentCount: Value(t.installmentCount),
      isPinned: Value(t.isPinned),
      pinnedAt: Value(t.pinnedAt),
      deletedAt: Value(t.deletedAt),
      createdAt: Value(t.createdAt ?? now),
      updatedAt: Value(now),
    );
  }

  // ---------------------------------------------------------------------------
  // CRUD
  // ---------------------------------------------------------------------------

  @override
  Future<List<domain.Transaction>> getAll() async {
    try {
      // Use LEFT JOIN to include paid installments from parcelas_progress.
      final rows = await _db.customSelect(
          '''
        SELECT l.id, l.descricao, l.valor, l.is_receita, l.data, l.categoria,
               l.observacao, l.installment_count, l.is_pinned, l.pinned_at,
               l.deleted_at, l.created_at, l.updated_at,
               COALESCE(p.paid_count, 0) AS paid_count
        FROM lancamentos l
        LEFT JOIN parcelas_progress p ON p.lancamento_id = l.id
        WHERE l.deleted_at IS NULL
        ORDER BY l.is_pinned DESC, l.pinned_at DESC, l.data DESC
      ''').get();

      return rows.map((r) {
        final id = r.read<int>('id');
        final descricao = r.read<String?>('descricao');
        final valor = r.read<double>('valor');
        final isReceita = r.read<int>('is_receita') == 1;
        final data = r.read<DateTime>('data');
        final categoria = r.read<String>('categoria');
        final observacao = r.read<String?>('observacao');
        final installmentCount = r.read<int>('installment_count');
        final isPinned = r.read<int>('is_pinned') == 1;
        final pinnedAt = r.read<DateTime?>('pinned_at');
        final deletedAt = r.read<DateTime?>('deleted_at');
        final createdAt = r.read<DateTime?>('created_at');
        final updatedAt = r.read<DateTime?>('updated_at');
        final paidCount = r.read<int>('paid_count');
        return domain.Transaction(
          id: id,
          descricao: descricao,
          valor: valor,
          isReceita: isReceita,
          data: data,
          categoria: categoria,
          observacao: observacao,
          installmentCount: installmentCount,
          paidInstallmentsCount: paidCount,
          isPinned: isPinned,
          pinnedAt: pinnedAt,
          deletedAt: deletedAt,
          createdAt: createdAt,
          updatedAt: updatedAt,
        );
      }).toList();
    } catch (e, st) {
      // ignore: avoid_print
      print('[REPO ERROR] getAll() falhou: $e');
      // ignore: avoid_print
      print('[REPO ERROR] stacktrace: $st');

      // If the failure is due to a missing parcelas_progress table,
      // apply a safe fallback query that omits the LEFT JOIN and
      // assumes paid_count = 0. This prevents a hard crash on older
      // or inconsistent databases while we repair schema in AppDatabase.
      final msg = e.toString().toLowerCase();
      if (msg.contains('no such table') && msg.contains('parcelas_progress')) {
        try {
          // Fallback: same fields but with paid_count = 0
          final rows = await _db.customSelect(
              '''
            SELECT l.id, l.descricao, l.valor, l.is_receita, l.data, l.categoria,
                   l.observacao, l.installment_count, l.is_pinned, l.pinned_at,
                   l.deleted_at, l.created_at, l.updated_at,
                   0 AS paid_count
            FROM lancamentos l
            WHERE l.deleted_at IS NULL
            ORDER BY l.is_pinned DESC, l.pinned_at DESC, l.data DESC
          ''').get();

          return rows.map((r) {
            final id = r.read<int>('id');
            final descricao = r.read<String?>('descricao');
            final valor = r.read<double>('valor');
            final isReceita = r.read<int>('is_receita') == 1;
            final data = r.read<DateTime>('data');
            final categoria = r.read<String>('categoria');
            final observacao = r.read<String?>('observacao');
            final installmentCount = r.read<int>('installment_count');
            final isPinned = r.read<int>('is_pinned') == 1;
            final pinnedAt = r.read<DateTime?>('pinned_at');
            final deletedAt = r.read<DateTime?>('deleted_at');
            final createdAt = r.read<DateTime?>('created_at');
            final updatedAt = r.read<DateTime?>('updated_at');
            final paidCount = r.read<int>('paid_count');
            return domain.Transaction(
              id: id,
              descricao: descricao,
              valor: valor,
              isReceita: isReceita,
              data: data,
              categoria: categoria,
              observacao: observacao,
              installmentCount: installmentCount,
              paidInstallmentsCount: paidCount,
              isPinned: isPinned,
              pinnedAt: pinnedAt,
              deletedAt: deletedAt,
              createdAt: createdAt,
              updatedAt: updatedAt,
            );
          }).toList();
        } catch (e2, st2) {
          // ignore: avoid_print
          print('[REPO ERROR] fallback getAll() também falhou: $e2');
          // ignore: avoid_print
          print('[REPO ERROR] stacktrace: $st2');
        }
      }

      rethrow;
    }
  }

  @override
  Future<void> upsert(domain.Transaction transaction) async {
    await _db
        .into(_db.lancamentos)
        .insertOnConflictUpdate(_toCompanion(transaction));

    // Ensure an entry exists in parcelas_progress with default 0 for paid_count.
    final id = transaction.id;
    if (id != null) {
      try {
        await _db.customStatement('INSERT OR IGNORE INTO parcelas_progress(lancamento_id, paid_count) VALUES ($id, 0)');
      } catch (_) {}
    }
  }

  @override
  Future<void> delete(int id) async {
    await (_db.delete(_db.lancamentos)..where((t) => t.id.equals(id))).go();
  }

  @override
  Future<void> softDelete(int id) async {
    final now = DateTime.now();
    await (_db.update(_db.lancamentos)..where((t) => t.id.equals(id))).write(
      LancamentosCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  @override
  Future<void> restore(int id) async {
    final now = DateTime.now();
    await (_db.update(_db.lancamentos)..where((t) => t.id.equals(id))).write(
      LancamentosCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(now),
      ),
    );
  }

  @override
  Future<List<domain.Transaction>> getAllDeleted() async {
    try {
      final rows = await _db.customSelect(
          '''
        SELECT l.id, l.descricao, l.valor, l.is_receita, l.data, l.categoria,
               l.observacao, l.installment_count, l.is_pinned, l.pinned_at,
               l.deleted_at, l.created_at, l.updated_at,
               COALESCE(p.paid_count, 0) AS paid_count
        FROM lancamentos l
        LEFT JOIN parcelas_progress p ON p.lancamento_id = l.id
        WHERE l.deleted_at IS NOT NULL
        ORDER BY l.deleted_at DESC
      ''').get();

      return rows.map((r) {
        final id = r.read<int>('id');
        final descricao = r.read<String?>('descricao');
        final valor = r.read<double>('valor');
        final isReceita = r.read<int>('is_receita') == 1;
        final data = r.read<DateTime>('data');
        final categoria = r.read<String>('categoria');
        final observacao = r.read<String?>('observacao');
        final installmentCount = r.read<int>('installment_count');
        final isPinned = r.read<int>('is_pinned') == 1;
        final pinnedAt = r.read<DateTime?>('pinned_at');
        final deletedAt = r.read<DateTime?>('deleted_at');
        final createdAt = r.read<DateTime?>('created_at');
        final updatedAt = r.read<DateTime?>('updated_at');
        final paidCount = r.read<int>('paid_count');
        return domain.Transaction(
          id: id,
          descricao: descricao,
          valor: valor,
          isReceita: isReceita,
          data: data,
          categoria: categoria,
          observacao: observacao,
          installmentCount: installmentCount,
          paidInstallmentsCount: paidCount,
          isPinned: isPinned,
          pinnedAt: pinnedAt,
          deletedAt: deletedAt,
          createdAt: createdAt,
          updatedAt: updatedAt,
        );
      }).toList();
    } catch (e, st) {
      // ignore: avoid_print
      print('[REPO ERROR] getAllDeleted() falhou: $e');
      // ignore: avoid_print
      print('[REPO ERROR] stacktrace: $st');

      final msg = e.toString().toLowerCase();
      if (msg.contains('no such table') && msg.contains('parcelas_progress')) {
        try {
          final rows = await _db.customSelect(
              '''
            SELECT l.id, l.descricao, l.valor, l.is_receita, l.data, l.categoria,
                   l.observacao, l.installment_count, l.is_pinned, l.pinned_at,
                   l.deleted_at, l.created_at, l.updated_at,
                   0 AS paid_count
            FROM lancamentos l
            WHERE l.deleted_at IS NOT NULL
            ORDER BY l.deleted_at DESC
          ''').get();

          return rows.map((r) {
            final id = r.read<int>('id');
            final descricao = r.read<String?>('descricao');
            final valor = r.read<double>('valor');
            final isReceita = r.read<int>('is_receita') == 1;
            final data = r.read<DateTime>('data');
            final categoria = r.read<String>('categoria');
            final observacao = r.read<String?>('observacao');
            final installmentCount = r.read<int>('installment_count');
            final isPinned = r.read<int>('is_pinned') == 1;
            final pinnedAt = r.read<DateTime?>('pinned_at');
            final deletedAt = r.read<DateTime?>('deleted_at');
            final createdAt = r.read<DateTime?>('created_at');
            final updatedAt = r.read<DateTime?>('updated_at');
            final paidCount = r.read<int>('paid_count');
            return domain.Transaction(
              id: id,
              descricao: descricao,
              valor: valor,
              isReceita: isReceita,
              data: data,
              categoria: categoria,
              observacao: observacao,
              installmentCount: installmentCount,
              paidInstallmentsCount: paidCount,
              isPinned: isPinned,
              pinnedAt: pinnedAt,
              deletedAt: deletedAt,
              createdAt: createdAt,
              updatedAt: updatedAt,
            );
          }).toList();
        } catch (e2, st2) {
          // ignore: avoid_print
          print('[REPO ERROR] fallback getAllDeleted() também falhou: $e2');
          // ignore: avoid_print
          print('[REPO ERROR] stacktrace: $st2');
        }
      }

      rethrow;
    }
  }

  @override
  Future<void> markInstallmentPaid(int id) async {
    // Get installment_count for the lancamento
    final lanc = await (_db.select(_db.lancamentos)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (lanc == null) return;
    final total = lanc.installmentCount;

    // Get current paid count
    int paid = 0;
    try {
      final rows = await _db.customSelect('SELECT paid_count FROM parcelas_progress WHERE lancamento_id = $id').get();
      if (rows.isNotEmpty) {
        paid = rows.first.data['paid_count'] as int? ?? 0;
      }
    } catch (_) {
      paid = 0;
    }

    final newPaid = (paid + 1) <= total ? (paid + 1) : total;

    try {
      await _db.customStatement('INSERT OR REPLACE INTO parcelas_progress(lancamento_id, paid_count) VALUES ($id, $newPaid)');
    } catch (_) {}
  }
}
