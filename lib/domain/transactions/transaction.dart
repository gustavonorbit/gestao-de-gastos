/// Entidade de domínio para um lançamento financeiro.
///
/// `id`, `createdAt` e `updatedAt` são nulos antes da persistência — padrão
/// do projeto para entidades que passam pelo repository.
class Transaction {
  final int? id;
  final String? descricao;
  final double valor;
  /// `true` = entrada (receita), `false` = saída (despesa).
  final bool isReceita;
  final DateTime data;
  final String categoria;
  final String? observacao;
  /// Quantidade de parcelas (1 = à vista).
  final int installmentCount;
  /// Quantidade de parcelas já pagas.
  final int paidInstallmentsCount;
  /// Lançamento fixado no topo da lista.
  final bool isPinned;
  /// Momento em que foi fixado (ordenação estável).
  final DateTime? pinnedAt;
  final DateTime? deletedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Transaction({
    this.id,
    this.descricao,
    required this.valor,
    this.isReceita = false,
    required this.data,
    required this.categoria,
    this.observacao,
    this.installmentCount = 1,
    this.paidInstallmentsCount = 0,
    this.isPinned = false,
    this.pinnedAt,
    this.deletedAt,
    this.createdAt,
    this.updatedAt,
  });

  Transaction copyWith({
    int? id,
    String? descricao,
    double? valor,
    bool? isReceita,
    DateTime? data,
    String? categoria,
    String? observacao,
    int? installmentCount,
    int? paidInstallmentsCount,
    bool? isPinned,
    DateTime? pinnedAt,
    DateTime? deletedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Transaction(
      id: id ?? this.id,
      descricao: descricao ?? this.descricao,
      valor: valor ?? this.valor,
      isReceita: isReceita ?? this.isReceita,
      data: data ?? this.data,
      categoria: categoria ?? this.categoria,
      observacao: observacao ?? this.observacao,
      installmentCount: installmentCount ?? this.installmentCount,
      paidInstallmentsCount: paidInstallmentsCount ?? this.paidInstallmentsCount,
      isPinned: isPinned ?? this.isPinned,
      pinnedAt: pinnedAt ?? this.pinnedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
