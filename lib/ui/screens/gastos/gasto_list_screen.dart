import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:educa_plus/ui/widgets/bottom_action_area.dart';

class GastoListScreen extends StatelessWidget {
  const GastoListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gastos'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            // Placeholder area for list of gastos. Business logic/providers
            // will be added later when the transactions domain is wired.
            Expanded(
              child: Center(
                child: Text(
                  'Nenhum gasto cadastrado ainda',
                  style: TextStyle(fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomActionArea(
        child: ElevatedButton.icon(
          onPressed: () => context.go('/gastos/nova'),
          icon: const Icon(Icons.add),
          label: const Text('Adicionar Gasto'),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
          ),
        ),
      ),
    );
  }
}
