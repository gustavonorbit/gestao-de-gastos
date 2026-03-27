import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:educa_plus/data/database.dart';
import 'package:educa_plus/app/providers.dart';
import 'package:educa_plus/providers/transactions_provider.dart';
import 'package:educa_plus/providers/renda_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

/// Magic bytes for a valid SQLite database.
const _sqliteMagic = <int>[
  0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66,
  0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00,
];

/// Required tables that must exist in a valid backup of this app.
const _requiredTables = <String>[
  'lancamentos',
  'configuracoes',
];

/// File extension for backup files.
const _backupExtension = '.gestaogastos.db';

/// Current app schema version. Kept here so validation can compare without
/// instantiating `AppDatabase` and risking interference with the live DB.
const _appSchemaVersion = 16;

/// Path to the live database file.
Future<String> _liveDatabasePath() async {
  final dir = await getApplicationDocumentsDirectory();
  return p.join(dir.path, 'educa_plus.sqlite');
}

/// Result of a backup validation.
class BackupValidationResult {
  final bool valid;
  final String? error;
  BackupValidationResult.ok() : valid = true, error = null;
  BackupValidationResult.fail(this.error) : valid = false;
}

// ---------------------------------------------------------------------------
// BACKUP (export)
// ---------------------------------------------------------------------------

/// Creates a backup of the live database and shares it via the system share
/// sheet.  Performs a WAL checkpoint before copying to ensure all data is
/// flushed to the main database file.
Future<File> generateBackupFile(AppDatabase db) async {
  // EXPORT FILE 1: início da geração
  // ignore: avoid_print
  print('[EXPORT FILE 1] Iniciando geração do arquivo de backup');

  final livePath = await _liveDatabasePath();

  // EXPORT FILE 2: WAL checkpoint
  try {
    await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    // ignore: avoid_print
    print('[EXPORT FILE 2] WAL checkpoint executado');
  } catch (e, st) {
    // ignore: avoid_print
    print('[EXPORT FILE 2][WARN] WAL checkpoint falhou: $e');
    // ignore: avoid_print
    print(st.toString());
  }

  // Prepare backup path
  final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
  final dir = await getTemporaryDirectory();
  final appName = 'gestaogastos';
  final versionTag = 'v${db.schemaVersion}';
  final backupFilename = '${appName}_backup_${versionTag}_$timestamp$_backupExtension';
  final backupPath = p.join(dir.path, backupFilename);

  // EXPORT FILE 3: copiar arquivo
  try {
    await File(livePath).copy(backupPath);
    // ignore: avoid_print
    print('[EXPORT FILE 3] Copiado para: $backupPath');
  } catch (e, st) {
    // ignore: avoid_print
    print('[EXPORT FILE 3][ERROR] Falha ao copiar DB para backup: $e');
    // ignore: avoid_print
    print(st.toString());
    rethrow;
  }

  // Attempt to copy auxiliary -wal/-shm but don't fail if they don't copy.
  for (final suffix in ['-wal', '-shm']) {
    try {
      final src = File('$livePath$suffix');
      if (await src.exists()) {
        await src.copy('$backupPath$suffix');
        // ignore: avoid_print
        print('[EXPORT FILE 3] Copiado auxiliar $suffix para $backupPath$suffix');
      }
    } catch (e, st) {
      // ignore: avoid_print
      print('[EXPORT FILE 3][WARN] Falha ao copiar $suffix: $e');
      // ignore: avoid_print
      print(st.toString());
    }
  }

  // EXPORT FILE 4/5: existência e tamanho
  final f = File(backupPath);
  final exists = await f.exists();
  final size = exists ? await f.length() : 0;
  // ignore: avoid_print
  print('[EXPORT FILE 4] path=$backupPath');
  // ignore: avoid_print
  print('[EXPORT FILE 5] exists=$exists size=$size');

  if (!exists || size == 0) {
    final err = 'Arquivo de backup inválido: exists=$exists size=$size';
    // ignore: avoid_print
    print('[EXPORT FILE ERROR] $err');
    throw Exception(err);
  }

  // EXPORT FILE 6: Conteúdo do DB gerado — logar contagens úteis.
  try {
    // Use sqlite3 directly in read-only mode to inspect the copied DB
    // without touching Drift or any QueryExecutor state.
    final db = sqlite3.sqlite3.open(backupPath, mode: sqlite3.OpenMode.readOnly);
    try {
      final cntLanc = db.select('SELECT COUNT(*) AS c FROM lancamentos');
      final cntCfg = db.select('SELECT COUNT(*) AS c FROM configuracoes');
      final lancC = cntLanc.isNotEmpty ? cntLanc.first['c'] : null;
      final cfgC = cntCfg.isNotEmpty ? cntCfg.first['c'] : null;
      // ignore: avoid_print
      print('[EXPORT FILE 6] Contagens: lancamentos=$lancC configuracoes=$cfgC');
    } catch (e, st) {
      // ignore: avoid_print
      print('[EXPORT FILE 6][WARN] Falha ao obter contagens do backup: $e');
      // ignore: avoid_print
      print(st.toString());
    } finally {
      db.dispose();
    }
  } catch (e, st) {
    // ignore: avoid_print
    print('[EXPORT FILE 6][WARN] Não foi possível abrir backup para contagem: $e');
    // ignore: avoid_print
    print(st.toString());
  }

  // EXPORT FILE 7: geração concluída
  // ignore: avoid_print
  print('[EXPORT FILE 7] Geração concluída com sucesso');
  return f;
}

/// Share the backup file using SharePlus. This function is defensive and
/// logs detailed steps so share failures can be distinguished from file
/// generation issues.
Future<void> shareBackupFile(File backupFile) async {
  // SHARE 1: preliminaries
  try {
    // Basic validations
    if (backupFile.path.isEmpty) throw Exception('Backup path vazio');
    if (!backupFile.existsSync()) throw Exception('Backup file não existe: ${backupFile.path}');
    final size = backupFile.lengthSync();
    if (size == 0) throw Exception('Backup file vazio: ${backupFile.path}');

    // Log path and size
    // ignore: avoid_print
    print('[SHARE 1] path=${backupFile.path}');
    // ignore: avoid_print
    print('[SHARE 2] files_count=1');
    final base = p.basename(backupFile.path);
    final ext = p.extension(backupFile.path);
    // ignore: avoid_print
    print('[SHARE 3] filename=$base extension=$ext size=$size');

    // Build XFile defensively
    final xfile = XFile(backupFile.path);

    // SHARE 4: before share
    // ignore: avoid_print
    print('[SHARE 4] About to call Share.shareXFiles');

    try {
      await SharePlus.instance.share(
        ShareParams(
          text: 'Backup do Gestão de Gastos',
          files: [xfile],
        ),
      );
      // SHARE 5: after share
      // ignore: avoid_print
      print('[SHARE 5] SharePlus.instance.share completed');
    } catch (e, st) {
      // ignore: avoid_print
      print('[SHARE ERROR] Falha ao compartilhar: $e');
      // ignore: avoid_print
      print('[SHARE ERROR] stacktrace: $st');
      rethrow;
    }
  } catch (e, st) {
    // ignore: avoid_print
    print('[SHARE FLOW ERROR] Erro no fluxo de compartilhamento: $e');
    // ignore: avoid_print
    print('[SHARE FLOW ERROR] stacktrace: $st');
    rethrow;
  }
}

/// Export (diagnóstico): gera o arquivo mas NÃO chama o share.
Future<File> exportBackup(AppDatabase db) async {
  final file = await generateBackupFile(db);
  // Log final result for UI consumption.
  // ignore: avoid_print
  print('[EXPORT DIAG] Backup gerado em: ${file.path} (${await file.length()} bytes)');
  return file;
}

// ---------------------------------------------------------------------------
// VALIDATION (5 layers)
// ---------------------------------------------------------------------------

/// Validates a candidate backup file through five security layers before it
/// can be used for restore.
///
/// 1. File exists and size > 0.
/// 2. SQLite magic bytes.
/// 3. PRAGMA integrity_check.
/// 4. user_version compatible with current schema.
/// 5. Required tables present.
Future<BackupValidationResult> validateBackup(String path, {int? currentSchema}) async {
  // --- Layer 1: existence & size ---
  final file = File(path);
  if (!await file.exists()) {
    return BackupValidationResult.fail('Arquivo não encontrado.');
  }
  final length = await file.length();
  if (length == 0) {
    return BackupValidationResult.fail('Arquivo vazio.');
  }

  // --- Layer 2: SQLite magic bytes ---
  final raf = await file.open(mode: FileMode.read);
  try {
    final Uint8List header = await raf.read(16);
    for (var i = 0; i < _sqliteMagic.length; i++) {
      if (i >= header.length || header[i] != _sqliteMagic[i]) {
        return BackupValidationResult.fail(
            'O arquivo não é um banco SQLite válido.');
      }
    }
  } finally {
    await raf.close();
  }

  // Open the candidate DB using low-level sqlite3 in read-only mode so we
  // don't touch Drift internals or the live DB. This avoids errors like
  // "Tried to run an operation without first calling QueryExecutor.ensureOpen()".
  try {
    final db = sqlite3.sqlite3.open(path, mode: sqlite3.OpenMode.readOnly);
    try {
      // --- Layer 3: integrity_check ---
      final integrityRows = db.select('PRAGMA integrity_check');
      final integrityResult = integrityRows.isNotEmpty ? integrityRows.first['integrity_check'] : null;
      if (integrityResult != 'ok') {
        return BackupValidationResult.fail('Banco corrompido: $integrityResult');
      }

      // --- Layer 4: user_version ---
      final versionRows = db.select('PRAGMA user_version');
      final version = versionRows.isNotEmpty ? (versionRows.first['user_version'] as int) : 0;
      final appSchema = currentSchema ?? _appSchemaVersion;
      if (version > appSchema) {
        return BackupValidationResult.fail('Versão do backup ($version) é mais recente que a do app ($appSchema).');
      }

      // --- Layer 5: required tables ---
      final tableRows = db.select("SELECT name FROM sqlite_master WHERE type='table'");
      final existingTables = tableRows.map((r) => r['name'] as String).toSet();
      for (final table in _requiredTables) {
        if (!existingTables.contains(table)) {
          return BackupValidationResult.fail('Tabela obrigatória "${table}" não encontrada no backup.');
        }
      }

      // If the backup schema is new enough, ensure parcelas_progress exists
      // (introduced in schema v16).
      if (version >= 16 && !existingTables.contains('parcelas_progress')) {
        return BackupValidationResult.fail('Tabela obrigatória "parcelas_progress" não encontrada no backup (schema>=16).');
      }

      // ── PONTO 3: conteúdo do ARQUIVO IMPORTADO / CANDIDATO ──────────────
      try {
        final cntLanc = db.select('SELECT COUNT(*) AS c FROM lancamentos');
        final cntCfg = db.select('SELECT COUNT(*) AS c FROM configuracoes');
        final lancSample = db.select('SELECT id, descricao, valor, deleted_at FROM lancamentos LIMIT 2');
        final cfgSample = db.select('SELECT chave, valor FROM configuracoes LIMIT 2');
        final active = db.select('SELECT COUNT(*) AS c FROM lancamentos WHERE deleted_at IS NULL');
        final deleted = db.select('SELECT COUNT(*) AS c FROM lancamentos WHERE deleted_at IS NOT NULL');
        // ignore: avoid_print
        print('[RESTORE PONTO-3] Candidato: path=$path size=$length');
        // ignore: avoid_print
        print('[RESTORE PONTO-3] lancamentos total=${cntLanc.isNotEmpty ? cntLanc.first['c'] : null} ativos=${active.isNotEmpty ? active.first['c'] : null} deletados=${deleted.isNotEmpty ? deleted.first['c'] : null}');
        // ignore: avoid_print
        print('[RESTORE PONTO-3] configuracoes=${cntCfg.isNotEmpty ? cntCfg.first['c'] : null}');
        // ignore: avoid_print
        print('[RESTORE PONTO-3] sample lancamentos=$lancSample');
        // ignore: avoid_print
        print('[RESTORE PONTO-3] sample configuracoes=$cfgSample');
      } catch (e, st) {
        // ignore: avoid_print
        print('[RESTORE PONTO-3] Falha ao logar candidato: $e');
        // ignore: avoid_print
        print(st.toString());
      }
    } finally {
      db.dispose();
    }
  } catch (e, st) {
    // If opening the DB at low level failed, return a descriptive error.
    // ignore: avoid_print
    print('[VALIDATE][ERROR] Failed to open candidate DB with sqlite3: $e');
    // ignore: avoid_print
    print(st.toString());
    return BackupValidationResult.fail('Falha ao abrir o arquivo de backup: $e');
  }

  return BackupValidationResult.ok();
}

// ---------------------------------------------------------------------------
// RESTORE (temp-file-swap with rollback + clean app restart)
// ---------------------------------------------------------------------------

/// Invalida todos os providers de dados e incrementa [appRestartKeyProvider]
/// para forçar reconstrução limpa do widget-tree.
///
/// Chamado SOMENTE após o swap de arquivos e NUNCA antes do close do banco.
void _forceCleanRestart(WidgetRef ref) {
  // Invalidate root providers first (db -> repository) and then leaves.
  // This ensures that when leaf providers rebuild they observe freshly
  // recreated parent providers (new DB/repository) instead of referencing
  // a closed/old instance which could lead to empty results or errors.
  ref.invalidate(dbProvider);
  ref.invalidate(transactionRepositoryProvider);
  ref.invalidate(rendaNotifierProvider);
  ref.invalidate(transactionsNotifierProvider);
  ref.invalidate(deletedTransactionsNotifierProvider);

  // Incrementa o restart key — EducaApp envolve MaterialApp.router em
  // KeyedSubtree(key: ValueKey(restartKey)), então toda a árvore é
  // descartada e reconstruída do zero na próxima frame.
  ref.read(appRestartKeyProvider.notifier).increment();
}

/// Restores a backup file using a safe temp-file-swap strategy:
///
/// 1. Copy imported file to `.restore_tmp`.
/// 2. Validate the temporary copy (5 layers) — **conexão SQLite isolada**,
///    sem usar o [AppDatabase] principal.
/// 3. WAL checkpoint + close na conexão principal (último uso de Drift).
/// 4. Swap apenas com operações de arquivo: live → `.restore_old`, tmp → live.
/// 5. Rollback em caso de erro (`.restore_old` → live).
/// 6. Cleanup de temporários em `finally`.
/// 7. [_forceCleanRestart] invalida todos os providers e dispara rebuild
///    completo do widget-tree via [appRestartKeyProvider].
///
/// **Após `currentDb.close()`, NENHUMA operação usa Drift, repositories ou
/// providers que toquem o banco.**
///
/// Returns null on success or an error message on failure.
Future<String?> restoreBackup(String importedPath, WidgetRef ref) async {
  final livePath = await _liveDatabasePath();
  final tmpPath = '$livePath.restore_tmp';
  final oldPath = '$livePath.restore_old';

  try {
    // 1. Copy imported file to tmp. ----------------------------------------
    await File(importedPath).copy(tmpPath);

    // 2. Validate with ISOLATED connection. --------------------------------
    //    validateBackup() opens a NativeDatabase diretamente, sem tocar no
    //    AppDatabase do app. Conexão isolada → sem risco de efeito colateral.
    final validation = await validateBackup(tmpPath);
    if (!validation.valid) {
      return validation.error;
    }

    // 3. WAL checkpoint + close (ÚLTIMO uso de Drift neste fluxo). ----------
    //    Após close(), NENHUMA operação Drift/repository/provider-read que
    //    toque o banco é permitida.
    final currentDb = ref.read(dbProvider);
    try {
      await currentDb.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      // ignore: avoid_print
      print('[RESTORE] WAL checkpoint executed before close');
    } catch (e, st) {
      // ignore: avoid_print
      print('[RESTORE][WARN] WAL checkpoint before close failed: $e');
      // ignore: avoid_print
      print(st.toString());
    }

    try {
      await currentDb.close();
      // ignore: avoid_print
      print('[RESTORE] currentDb.close() succeeded');
    } catch (e, st) {
      // If we cannot close the live DB reliably, abort the restore and do
      // not proceed with file swap to avoid corrupting the live DB.
      // ignore: avoid_print
      print('[RESTORE][ERROR] Failed to close current DB before swap: $e');
      // ignore: avoid_print
      print(st.toString());
      return 'Falha ao fechar o banco atual antes do restore: $e';
    }

    // ═══════════════════════════════════════════════════════════════════════
    //  A PARTIR DAQUI — SOMENTE operações de ARQUIVO. DRIFT PROIBIDO.
    // ═══════════════════════════════════════════════════════════════════════

    // 4. Swap: live → old, tmp → live. -------------------------------------
    final liveFile = File(livePath);
    try {
      if (await liveFile.exists()) {
        await liveFile.rename(oldPath);
        // ignore: avoid_print
        print('[RESTORE] Renamed live -> old: $livePath -> $oldPath');
      }
    } catch (e, st) {
      // ignore: avoid_print
      print('[RESTORE][ERROR] Failed to rename live to old: $e');
      // ignore: avoid_print
      print(st.toString());
      throw e;
    }

    try {
      await File(tmpPath).rename(livePath);
      // ignore: avoid_print
      print('[RESTORE] Renamed tmp -> live: $tmpPath -> $livePath');
      // After swapping the files, run a small, idempotent repair on the
      // newly placed live DB to ensure critical tables required by the
      // current app schema exist (notably `parcelas_progress`) and to
      // align `user_version` when appropriate. This helps compatibility
      // for older backups that may not contain the newer tables and
      // prevents queries from failing on reopen.
      try {
        final repairDb = NativeDatabase(File(livePath));
        try {
          await repairDb.runCustom('''
            CREATE TABLE IF NOT EXISTS parcelas_progress (
              lancamento_id INTEGER NOT NULL PRIMARY KEY,
              paid_count INTEGER NOT NULL DEFAULT 0
            );
          ''');
          // Ensure user_version is at least the app schema version so
          // migrations/onUpgrade behave coherently on the next open.
          try {
            final verRows = await repairDb.runSelect('PRAGMA user_version', const []);
            final current = verRows.isNotEmpty ? (verRows.first['user_version'] as int? ?? 0) : 0;
            if (current < AppDatabase().schemaVersion) {
              await repairDb.runCustom('PRAGMA user_version = ${AppDatabase().schemaVersion}');
            }
          } catch (e, st) {
            // ignore: avoid_print
            print('[RESTORE][WARN] Failed to check/adjust user_version: $e');
            // ignore: avoid_print
            print(st.toString());
          }
        } finally {
          try {
            await repairDb.close();
          } catch (_) {}
        }
      } catch (e, st) {
        // ignore: avoid_print
        print('[RESTORE][WARN] Schema repair after swap failed: $e');
        // ignore: avoid_print
        print(st.toString());
      }
    } catch (e, st) {
      // ignore: avoid_print
      print('[RESTORE][ERROR] Failed to rename tmp to live: $e');
      // ignore: avoid_print
      print(st.toString());
      // attempt rollback by restoring old -> live in catch below
      rethrow;
    }

    // Remove WAL/SHM que sobraram no path live para que o novo DB abra limpo.
    for (final suffix in ['-wal', '-shm']) {
      try {
        final f = File('$livePath$suffix');
        if (await f.exists()) {
          await f.delete();
          // ignore: avoid_print
          print('[RESTORE] Deleted auxiliary after swap: $livePath$suffix');
        }
      } catch (e, st) {
        // ignore: avoid_print
        print('[RESTORE][WARN] Could not delete $livePath$suffix: $e');
        // ignore: avoid_print
        print(st.toString());
      }
    }

    // ── PONTO 4: conteúdo do LIVE DB APÓS O SWAP (somente stats de arquivo,
    //    SEM abrir NativeDatabase para não recriar WAL/SHM). ────────────────
    try {
      final swappedFile = File(livePath);
      final swappedExists = await swappedFile.exists();
      final swappedSize = swappedExists ? await swappedFile.length() : 0;
      final walExists = await File('$livePath-wal').exists();
      final shmExists = await File('$livePath-shm').exists();
      // ignore: avoid_print
      print('[RESTORE PONTO-4] Live DB após swap: path=$livePath exists=$swappedExists size=$swappedSize wal=$walExists shm=$shmExists');
    } catch (e) {
      // ignore: avoid_print
      print('[RESTORE PONTO-4] Falha ao stat do live DB: $e');
    }

    // Persist a small flag so the freshly rebuilt tree can show a success
    // message to the user even after the KeyedSubtree rebuild.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('last_restore_success', true);
      // ignore: avoid_print
      print('[RESTORE] Wrote last_restore_success flag to shared preferences');
    } catch (e, st) {
      // ignore: avoid_print
      print('[RESTORE][WARN] Could not write restore success flag: $e');
      // ignore: avoid_print
      print(st.toString());
    }

    // 5. Restart limpo — invalida providers + rebuild do widget-tree. -------
    _forceCleanRestart(ref);

    return null; // success
  } catch (e, st) {
    // 6. ROLLBACK — raw file ops only. -------------------------------------
    try {
      final oldFile = File(oldPath);
      if (await oldFile.exists()) {
        final brokenLive = File(livePath);
        if (await brokenLive.exists()) await brokenLive.delete();
        await oldFile.rename(livePath);
      }
      // Rebuild limpo mesmo no rollback para garantir que o app volte a um
      // estado consistente com o arquivo restaurado (o original).
      _forceCleanRestart(ref);
    } catch (_) {
      // last-resort; we can't do much more here.
    }
    // ignore: avoid_print
    print('[RESTORE][ERROR] Exception during restore flow: $e');
    // ignore: avoid_print
    print(st.toString());
    return 'Erro durante restauração: $e';
  } finally {
    // 7. CLEANUP — always remove temporaries. ------------------------------
    for (final path in [tmpPath, oldPath]) {
      try {
        final f = File(path);
        if (await f.exists()) {
          await f.delete();
          // ignore: avoid_print
          print('[RESTORE] Deleted temporary file: $path');
        }
      } catch (e, st) {
        // ignore: avoid_print
        print('[RESTORE][WARN] Failed to delete temporary $path: $e');
        // ignore: avoid_print
        print(st.toString());
      }
    }
    for (final base in [tmpPath, oldPath]) {
      for (final suffix in ['-wal', '-shm']) {
        try {
          final f = File('$base$suffix');
          if (await f.exists()) {
            await f.delete();
            // ignore: avoid_print
            print('[RESTORE] Deleted auxiliary temp file: $base$suffix');
          }
        } catch (e, st) {
          // ignore: avoid_print
          print('[RESTORE][WARN] Failed to delete $base$suffix: $e');
          // ignore: avoid_print
          print(st.toString());
        }
      }
    }
  }
}
