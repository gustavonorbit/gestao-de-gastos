import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:educa_plus/app/feature_flags.dart';
import 'package:educa_plus/providers/renda_provider.dart';
import 'package:educa_plus/ui/feedback/app_feedback.dart';

class ConfigScreen extends ConsumerStatefulWidget {
  const ConfigScreen({super.key});

  @override
  ConsumerState<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends ConsumerState<ConfigScreen> {
  final _rendaCtrl = TextEditingController();
  bool _rendaDirty = false;

  @override
  void dispose() {
    _rendaCtrl.dispose();
    super.dispose();
  }

  void _initRendaController(double renda) {
    if (!_rendaDirty) {
      final text = renda > 0 ? renda.toStringAsFixed(2).replaceAll('.', ',') : '';
      if (_rendaCtrl.text != text) {
        _rendaCtrl.text = text;
      }
    }
  }

  Future<void> _saveRenda() async {
    final raw = _rendaCtrl.text.trim().replaceAll(',', '.');
    final value = double.tryParse(raw) ?? 0.0;
    if (value < 0) {
      AppFeedback.show(context, message: 'Valor inválido', type: FeedbackType.error);
      return;
    }
    await ref.read(rendaNotifierProvider.notifier).setRenda(value);
    _rendaDirty = false;
    if (!mounted) return;
    AppFeedback.success(context, 'Renda atualizada');
  }

  Widget _buildConfigCard({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required String route,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final borderRadius = BorderRadius.circular(14.0);

    return Material(
      color: colorScheme.surfaceContainerHighest,
      elevation: 1,
      borderRadius: borderRadius,
      child: InkWell(
        borderRadius: borderRadius,
        onTap: () => context.push(route),
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withOpacity(0.10),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(icon,
                      size: 30, color: colorScheme.primary),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13.5,
                        color: colorScheme.onSurface.withOpacity(0.75),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.chevron_right, color: colorScheme.primary),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final renda = ref.watch(rendaProvider);
    _initRendaController(renda);
    final fmt = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            // ----- Renda mensal card -----
            Card(
              elevation: 1,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Renda Mensal',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('Valor usado no card de resumo da home',
                        style: theme.textTheme.bodySmall),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _rendaCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: 'Valor (${fmt.format(renda)})',
                              prefixText: 'R\$ ',
                            ),
                            onChanged: (_) => _rendaDirty = true,
                          ),
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton(
                          onPressed: _saveRenda,
                          child: const Text('Salvar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            _buildConfigCard(
              context: context,
              icon: Icons.accessibility_new,
              title: 'Acessibilidade',
              subtitle: 'Ajustes de visual e usabilidade',
              route: '/configuracoes/acessibilidade',
            ),
            const SizedBox(height: 14),
            _buildConfigCard(
              context: context,
              icon: Icons.restore_from_trash,
              title: 'Lixeira',
              subtitle: 'Itens removidos do sistema',
              route: '/configuracoes/lixeira',
            ),
            const SizedBox(height: 14),
            if (isBackupEnabled) ...[
              _buildConfigCard(
                context: context,
                icon: Icons.cloud_upload_outlined,
                title: 'Backup',
                subtitle: 'Segurança e recuperação de dados',
                route: '/configuracoes/backup',
              ),
              const SizedBox(height: 14),
            ],
            const SizedBox(height: 8),
            // small footer spacing to make the list look airy on small devices
            SizedBox(height: theme.visualDensity.vertical * 8 + 8),
          ],
        ),
      ),
    );
  }
}
