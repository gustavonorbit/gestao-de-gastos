import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:educa_plus/ui/widgets/bottom_action_area.dart';
import 'package:educa_plus/ui/feedback/app_feedback.dart';
import 'package:go_router/go_router.dart';
import 'package:educa_plus/providers/transactions_provider.dart';
import 'package:educa_plus/domain/transactions/transaction.dart' as domain;
import 'package:shared_preferences/shared_preferences.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _isAdding = false;
  bool _isReceita = false;
  bool _faturaExpanded = false;
  final _descricaoCtrl = TextEditingController();
  final _valorCtrl = TextEditingController();
  final _observacaoCtrl = TextEditingController();
  int _parcelas = 1;

  @override
  void dispose() {
    _descricaoCtrl.dispose();
    _valorCtrl.dispose();
    _observacaoCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final had = prefs.getBool('last_restore_success') ?? false;
        if (had) {
          // Remove flag and show a visible confirmation to the user.
          await prefs.remove('last_restore_success');
          if (!mounted) return;
          AppFeedback.success(context, 'Backup restaurado com sucesso');
        }
      } catch (e, st) {
        // ignore: avoid_print
        print('[HOME] Failed to show restore confirmation: $e');
        // ignore: avoid_print
        print(st.toString());
      }
    });
  }

  void _startAdd({required bool isReceita}) {
    setState(() {
      _isAdding = true;
      _isReceita = isReceita;
    });
    _descricaoCtrl.text = '';
    _valorCtrl.text = '';
    _observacaoCtrl.text = '';
    _parcelas = 1;
  }

  void _cancelAdd() {
    setState(() => _isAdding = false);
  }

  void _save() async {
    final desc = _descricaoCtrl.text.trim();
    final raw = _valorCtrl.text.trim().replaceAll(',', '.');
    final valor = double.tryParse(raw) ?? 0.0;
    if (desc.isEmpty) {
      AppFeedback.show(context, message: 'Descrição é obrigatória', type: FeedbackType.error);
      return;
    }
    if (valor <= 0) {
      AppFeedback.show(context, message: 'Valor inválido', type: FeedbackType.error);
      return;
    }

    final tx = domain.Transaction(
      valor: valor,
      data: DateTime.now(),
      descricao: desc,
      categoria: 'Outros',
      isReceita: _isReceita,
      observacao: _observacaoCtrl.text.trim().isEmpty ? null : _observacaoCtrl.text.trim(),
      installmentCount: _parcelas,
    );

    await ref.read(transactionsNotifierProvider.notifier).addTransaction(tx);
    if (!mounted) return;
    AppFeedback.success(context, 'Lançamento salvo com sucesso');
    setState(() => _isAdding = false);
  }

  // ---------------------------------------------------------------------------
  // Edit dialog
  // ---------------------------------------------------------------------------

  Future<void> _showEditDialog(domain.Transaction t) async {
    final descCtrl = TextEditingController(text: t.descricao ?? '');
    final valorCtrl = TextEditingController(text: t.valor.toStringAsFixed(2).replaceAll('.', ','));
    final obsCtrl = TextEditingController(text: t.observacao ?? '');
    int parcelas = t.installmentCount;
    DateTime data = t.data;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Editar Lançamento'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(labelText: 'Descrição'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: valorCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Valor'),
                    ),
                    const SizedBox(height: 8),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text('Data: ${DateFormat.yMMMd('pt_BR').format(data)}'),
                        ),
                        IconButton(
                          icon: const Icon(Icons.calendar_today, size: 20),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: data,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              setDialogState(() => data = picked);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      value: parcelas,
                      items: List.generate(48, (i) => i + 1)
                          .map((n) => DropdownMenuItem(value: n, child: Text(n == 1 ? 'À vista' : '$n parcelas')))
                          .toList(),
                      onChanged: (v) => setDialogState(() => parcelas = v ?? 1),
                      decoration: const InputDecoration(labelText: 'Parcelas'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: obsCtrl,
                      decoration: const InputDecoration(labelText: 'Observação (opcional)'),
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
              ],
            );
          },
        );
      },
    );

    if (saved != true || !mounted) return;

    final rawVal = valorCtrl.text.trim().replaceAll(',', '.');
    final newValor = double.tryParse(rawVal) ?? t.valor;
    final descText = descCtrl.text.trim();
    if (descText.isEmpty) {
      AppFeedback.show(context, message: 'Descrição é obrigatória', type: FeedbackType.error);
      return;
    }
    if (newValor <= 0) {
      AppFeedback.show(context, message: 'Valor inválido', type: FeedbackType.error);
      return;
    }

    final updated = t.copyWith(
      descricao: descText,
      valor: newValor,
      data: data,
      observacao: obsCtrl.text.trim().isEmpty ? null : obsCtrl.text.trim(),
      installmentCount: parcelas,
    );

    await ref.read(transactionsNotifierProvider.notifier).updateTransaction(updated);
    if (!mounted) return;
    AppFeedback.success(context, 'Lançamento atualizado');

    descCtrl.dispose();
    valorCtrl.dispose();
    obsCtrl.dispose();
  }

  // ---------------------------------------------------------------------------
  // Dashboard card
  // ---------------------------------------------------------------------------

  Widget _buildDashboard() {
    final now = DateTime.now();
    final monthKey = DateTime(now.year, now.month);
    final expense = ref.watch(transactionsTotalExpenseForMonthProvider(monthKey));
    final fmt = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    // Invoice/fatura card now shows Saldo (primary) and Gasto Mensal (secondary).
    final totalDebt = ref.watch(totalOpenDebtProvider);
    final projection = ref.watch(futureDebtProjectionProvider(6));
    final income = ref.watch(transactionsTotalIncomeForMonthProvider(monthKey));
    final gastoMensal = ref.watch(gastoMensalProvider(monthKey));
    final saldo = income - gastoMensal;

    return GestureDetector(
      onTap: () => setState(() => _faturaExpanded = !_faturaExpanded),
      child: Material(
        elevation: 1,
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.surface,
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Primary: Saldo
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Saldo', style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 6),
                      Text(fmt.format(saldo), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                    ],
                  ),
                  Icon(_faturaExpanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
              const SizedBox(height: 8),
              // Secondary: Gasto Mensal
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Gasto Mensal', style: Theme.of(context).textTheme.bodySmall),
                  Text(fmt.format(gastoMensal), style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
              if (_faturaExpanded) ...[
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Dívida total', style: Theme.of(context).textTheme.bodySmall),
                    Text(fmt.format(totalDebt), style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Projeção (próximos meses)', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                SizedBox(
                  height: 64,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: projection.entries.map((e) {
                      final key = e.key;
                      final amt = e.value;
                      final label = DateFormat.MMM('pt_BR').format(key);
                      return Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: Theme.of(context).textTheme.bodySmall),
                            const SizedBox(height: 4),
                            Text(fmt.format(amt), style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Add card
  // ---------------------------------------------------------------------------

  Widget _buildAddCard() {
    final typeLabel = _isReceita ? 'Nova Entrada' : 'Nova Saída';
    final typeColor = _isReceita ? Colors.green.shade700 : Colors.red.shade700;
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          children: [
            Row(
              children: [
                Icon(_isReceita ? Icons.arrow_downward : Icons.arrow_upward,
                    color: typeColor, size: 20),
                const SizedBox(width: 6),
                Text(typeLabel,
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: typeColor)),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _descricaoCtrl,
              decoration: const InputDecoration(labelText: 'Descrição'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _valorCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Valor'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 1,
                  child: DropdownButtonFormField<int>(
                    value: _parcelas,
                    items: List.generate(48, (i) => i + 1)
                        .map((n) => DropdownMenuItem(value: n, child: Text(n == 1 ? 'À vista' : '$n')))
                        .toList(),
                    onChanged: (v) => setState(() => _parcelas = v ?? 1),
                    decoration: const InputDecoration(labelText: 'Parcelas'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _observacaoCtrl,
              decoration: const InputDecoration(labelText: 'Observação (opcional)'),
              maxLines: 2,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _cancelAdd,
                    child: const Text('Cancelar'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _save,
                    child: const Text('Salvar'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Transaction card
  // ---------------------------------------------------------------------------

  Widget _buildTransactionCard(domain.Transaction t, int index) {
    final fmt = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final shortDate = DateFormat('dd/MM').format(t.data);
    final parcelasText = t.installmentCount == 1 ? 'À vista' : '${t.installmentCount}x';

    return Dismissible(
      key: ValueKey(t.id ?? index),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Colors.red,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: (_) async {
        if (t.id == null) return false;
        await ref.read(transactionsNotifierProvider.notifier).removeTransaction(t.id!);
        if (mounted) {
          AppFeedback.show(context, message: 'Lançamento excluído', type: FeedbackType.info);
        }
        return false; // state already updated by notifier
      },
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 6),
        color: t.isPinned
            ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.15)
            : null,
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: t.isReceita ? Colors.green.shade700 : Colors.red.shade700,
            child: Icon(t.isReceita ? Icons.arrow_downward : Icons.arrow_upward, color: Colors.white),
          ),
          title: Row(
            children: [
              if (t.isPinned) ...[
                Icon(Icons.push_pin, size: 14, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 4),
              ],
              Expanded(child: Text(t.descricao ?? '(Sem descrição)', overflow: TextOverflow.ellipsis)),
            ],
          ),
          subtitle: Text('$parcelasText • $shortDate'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(fmt.format(t.valor), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              // Ícone de pagamento para saídas parceladas
              if (!t.isReceita && (t.installmentCount ?? 1) > 1) ...[
                Builder(builder: (ctx) {
                  final paid = t.paidInstallmentsCount;
                  final total = t.installmentCount;
                  if (paid < total) {
                    return IconButton(
                      tooltip: 'Quitar parcela',
                      icon: const Icon(Icons.attach_money, color: Colors.blueAccent),
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: ctx,
                          builder: (dctx) => AlertDialog(
                            title: const Text('Confirmar pagamento'),
                            content: Text('Marcar parcela ${paid + 1}/$total como paga?'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('Cancelar')),
                              ElevatedButton(onPressed: () => Navigator.pop(dctx, true), child: const Text('Quitar')),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          await ref.read(transactionsNotifierProvider.notifier).payInstallment(t.id!);
                          if (mounted) {
                            AppFeedback.show(context, message: 'Parcela marcada como paga', type: FeedbackType.success);
                          }
                        }
                      },
                    );
                  }
                  // Todas as parcelas pagas: mostrar apenas ícone verificado (sem texto)
                  return const Icon(Icons.check_circle, color: Colors.green);
                }),
                const SizedBox(width: 6),
              ],
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (action) async {
                  switch (action) {
                    case 'edit':
                      _showEditDialog(t);
                      break;
                    case 'pin':
                      await ref.read(transactionsNotifierProvider.notifier).togglePin(t);
                      if (mounted) {
                        AppFeedback.show(context,
                            message: t.isPinned ? 'Lançamento desfixado' : 'Lançamento fixado',
                            type: FeedbackType.info);
                      }
                      break;
                    case 'delete':
                      if (t.id == null) return;
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Mover para a lixeira?'),
                          content: const Text('O lançamento será movido para a lixeira. A exclusão definitiva só pode ser feita na Lixeira.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mover para lixeira')),
                          ],
                        ),
                      );
                      if (confirm == true) {
                        await ref.read(transactionsNotifierProvider.notifier).removeTransaction(t.id!);
                        if (mounted) AppFeedback.show(context, message: 'Lançamento movido para a lixeira', type: FeedbackType.success);
                      }
                      break;
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Editar')),
                  PopupMenuItem(
                    value: 'pin',
                    child: Text(t.isPinned ? 'Desfixar' : 'Fixar'),
                  ),
                  const PopupMenuItem(value: 'delete', child: Text('Excluir')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final asyncTxs = ref.watch(transactionsNotifierProvider);
    final txs = ref.watch(transactionsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gastos'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/configuracoes'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            _buildDashboard(),
            const SizedBox(height: 12),
            if (_isAdding) _buildAddCard(),
            const SizedBox(height: 8),
            Expanded(
              child: asyncTxs.isLoading && txs.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : txs.isEmpty
                      ? Center(child: Text('Nenhum lançamento ainda', style: Theme.of(context).textTheme.bodyMedium))
                      : ListView.builder(
                          itemCount: txs.length,
                          itemBuilder: (context, i) => _buildTransactionCard(txs[i], i),
                        ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomActionArea(
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isAdding ? null : () => _startAdd(isReceita: true),
                icon: const Icon(Icons.arrow_downward),
                label: const Text('Entrada'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isAdding ? null : () => _startAdd(isReceita: false),
                icon: const Icon(Icons.arrow_upward),
                label: const Text('Saída'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
