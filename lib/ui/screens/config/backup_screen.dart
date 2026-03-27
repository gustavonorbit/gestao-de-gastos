import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';

import 'package:educa_plus/app/providers.dart';
import 'package:educa_plus/services/backup_service.dart';
import 'package:educa_plus/ui/feedback/app_feedback.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  // ---------- EXPORT ----------
  Future<void> _doExport() async {
    setState(() => _busy = true);
    try {
      final db = ref.read(dbProvider);
      // Step A: generate backup file (separated responsibility)
      final file = await generateBackupFile(db);
      if (!mounted) return;
      final size = await file.length();
      AppFeedback.success(context,
          'Backup gerado com sucesso\n${file.path} (${size} bytes)');

      // Diagnostic: attempt to share but handle/share errors separately.
      try {
        await shareBackupFile(file);
      } catch (e) {
        // The file was generated successfully but share failed.
        if (!mounted) return;
        AppFeedback.show(context,
            message: 'Backup gerado, mas falha ao compartilhar: $e', type: FeedbackType.error);
      }
    } catch (e) {
      if (!mounted) return;
      AppFeedback.show(context,
          message: 'Erro ao gerar backup: $e', type: FeedbackType.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- IMPORT / RESTORE ----------
  Future<void> _doImport() async {
    // 1. Pick file.
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
    );
    if (result == null || result.files.single.path == null) return;
    final path = result.files.single.path!;

    if (!mounted) return;

    // 2. Confirmation dialog.
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restaurar backup?'),
        content: const Text(
            'O banco de dados atual será substituído pelo backup.\n\n'
            'Antes de prosseguir, o arquivo será validado em 5 etapas.\n'
            'Essa ação não pode ser desfeita.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Restaurar')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    // 3. Restore with validation + swap.
    setState(() => _busy = true);
    try {
      final error = await restoreBackup(path, ref);
      if (!mounted) return;
      if (error != null) {
        AppFeedback.show(context,
            message: error, type: FeedbackType.error);
      }
      // On success (error == null), restoreBackup already bumped
      // appRestartKeyProvider — the entire widget-tree will rebuild on the
      // next frame, landing the user on a fresh HomeScreen with the
      // restored data. No SnackBar needed (it would be lost anyway).
    } catch (e) {
      if (!mounted) return;
      AppFeedback.show(context,
          message: 'Erro inesperado: $e', type: FeedbackType.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- BUILD ----------
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Backup')),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // --- Export card ---
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.cloud_upload_outlined,
                                  color: theme.colorScheme.primary),
                              const SizedBox(width: 10),
                              Text('Exportar Backup',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Gera uma cópia do banco de dados e compartilha via sistema.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _doExport,
                              icon: const Icon(Icons.share),
                              label: const Text('Exportar'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // --- Import card ---
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.cloud_download_outlined,
                                  color: theme.colorScheme.primary),
                              const SizedBox(width: 10),
                              Text('Restaurar Backup',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Importa um backup salvo anteriormente.\n'
                            'O arquivo é verificado antes da restauração.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _doImport,
                              icon: const Icon(Icons.file_open_outlined),
                              label: const Text('Importar'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 32),

                  // --- Validation info ---
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Validações na restauração',
                            style: theme.textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        ...[
                          '1. Arquivo existe e tamanho > 0',
                          '2. Magic bytes SQLite válidos',
                          '3. Integridade do banco (PRAGMA integrity_check)',
                          '4. Versão do schema compatível',
                          '5. Tabelas obrigatórias presentes',
                        ].map((t) => Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(t, style: theme.textTheme.bodySmall),
                            )),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
