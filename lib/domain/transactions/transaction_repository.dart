import 'transaction.dart';

abstract class TransactionRepository {
  /// Returns all transactions.
  /// Returns all active (non-deleted) transactions.
  Future<List<Transaction>> getAll();

  /// Inserts or updates a transaction.
  Future<void> upsert(Transaction transaction);

  /// Deletes a transaction by id.
  /// Permanently deletes a transaction by id (hard delete).
  Future<void> delete(int id);

  /// Marks a transaction as deleted (soft delete).
  Future<void> softDelete(int id);

  /// Restores a soft-deleted transaction.
  Future<void> restore(int id);

  /// Mark the current installment of a transaction as paid (advances paid count).
  Future<void> markInstallmentPaid(int id);

  /// Returns only soft-deleted transactions.
  Future<List<Transaction>> getAllDeleted();
}
