import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:educa_plus/providers/transactions_provider.dart';
import 'package:educa_plus/ui/feedback/app_feedback.dart';

/// Tela de lixeira — placeholder para futura implementação com dados
/// financeiros. A versão anterior usava o domínio escolar (Turma) que foi
/// removido do fluxo principal.
class LixeiraScreen extends ConsumerWidget {
  const LixeiraScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncDeleted = ref.watch(deletedTransactionsNotifierProvider);
    final fmt = DateFormat('dd/MM');

    return Scaffold(
      appBar: AppBar(title: const Text('Lixeira')),
      body: asyncDeleted.when(
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.delete_outline, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text(
                    'Nenhum item na lixeira',
                    style: TextStyle(fontSize: 16, color: Colors.grey),
                  ),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            itemBuilder: (context, i) {
              final t = list[i];
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 6),
                child: ListTile(
                  title: Text(t.descricao ?? '(Sem descrição)', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${t.installmentCount == 1 ? 'À vista' : '${t.installmentCount}x'} • ${fmt.format(t.deletedAt ?? DateTime.now())}'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) async {
                      switch (action) {
                        case 'restore':
                          await ref.read(deletedTransactionsNotifierProvider.notifier).restore(t.id!);
                          if (context.mounted) AppFeedback.show(context, message: 'Lançamento restaurado', type: FeedbackType.success);
                          break;
                        case 'delete':
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Excluir definitivamente?'),
                              content: const Text('Esta ação removerá o lançamento permanentemente.'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                                ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await ref.read(deletedTransactionsNotifierProvider.notifier).hardDelete(t.id!);
                            if (context.mounted) AppFeedback.show(context, message: 'Lançamento apagado permanentemente', type: FeedbackType.info);
                          }
                          break;
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'restore', child: Text('Restaurar')),
                      const PopupMenuItem(value: 'delete', child: Text('Excluir permanentemente')),
                    ],
                  ),
                ),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => Center(child: Text('Erro: $e')),
      ),
    );
  }
}
