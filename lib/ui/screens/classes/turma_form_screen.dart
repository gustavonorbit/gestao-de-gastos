import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:educa_plus/domain/entities/turma.dart';
import 'package:educa_plus/providers/turma_notifier.dart';
import 'package:educa_plus/app/providers.dart'
    show alunoRepositoryProvider, turmaRepositoryProvider, dbProvider;
import 'package:educa_plus/ui/feedback/app_feedback.dart';
import '../students/student_name_parser.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:educa_plus/ui/widgets/bottom_action_area.dart';

enum _ImportSource { camera, gallery }

enum _StudentAddMethod { camera, gallery, manual }

/// Valid category slugs for the "lançamento" form.
const _kValidCategories = <String>{
  'alimentacao',
  'transporte',
  'moradia',
  'contas',
  'saude',
  'lazer',
  'educacao',
  'assinaturas',
  'compras',
  'investimentos',
  'outros',
};

class TurmaFormScreen extends ConsumerStatefulWidget {
  final int? turmaId;
  final bool autoPromptImportStudents;
  final void Function(void Function(List<String> names) setPendingNames)?
      debugBindPendingStudentsSetter;
  final String? debugInitialInstituicao;
  final String? debugInitialSerie;
  final String? debugInitialLetra;

  const TurmaFormScreen({
    super.key,
    this.turmaId,
    this.autoPromptImportStudents = false,
    this.debugBindPendingStudentsSetter,
    this.debugInitialInstituicao,
    this.debugInitialSerie,
    this.debugInitialLetra,
  });

  @override
  ConsumerState<TurmaFormScreen> createState() => _TurmaFormScreenState();
}

class _TurmaFormScreenState extends ConsumerState<TurmaFormScreen> {
  final _formKey = GlobalKey<FormState>();
  String? _selectedSerie;
  String? _selectedLetra;
  late TextEditingController _instituicaoController;
  late TextEditingController _disciplinaController;
  bool _ativa = true;
  bool _saving = false;

  bool _dirty = false;
  bool _dirtyDialogOpen = false;
  _TurmaSnapshot? _initialSnapshot;

  Turma? _editingTurma;

  late final ScrollController _scrollController;

  // Legacy student fields (kept for _save / domain compatibility).
  List<String> _pendingNames = [];
  List<_AlunoRow> _alunosAtivos = [];
  final Map<int, String> _editedActiveStudentNames = {};
  bool _importingStudents = false;
  // ignore: unused_field
  bool _loadingAlunos = false;
  // ignore: unused_field
  bool _shouldAutofocusPendingLast = false;

  static const List<String> _series = <String>[
    '1º', '2º', '3º', '4º', '5º',
    '6º', '7º', '8º', '9º', '10º',
  ];

  static final List<String> _letras = List<String>.generate(
      26, (i) => String.fromCharCode('A'.codeUnitAt(0) + i));

  // --------------- Currency helpers ---------------

  String _normalizeCurrencyPtBr(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';

    final padded = digits.padLeft(3, '0');
    final cents = padded.substring(padded.length - 2);
    final inteiro = padded.substring(0, padded.length - 2);

    final inteiroLimpo = inteiro.replaceFirst(RegExp(r'^0+'), '');
    final inteiroFinal = inteiroLimpo.isEmpty ? '0' : inteiroLimpo;

    return '$inteiroFinal,$cents';
  }

  double? _parseCurrencyPtBrToDouble(String raw) {
    final normalizado = _normalizeCurrencyPtBr(raw);
    if (normalizado.isEmpty) return null;
    final asDot = normalizado.replaceAll('.', '').replaceAll(',', '.');
    return double.tryParse(asDot);
  }

  // --------------- Lifecycle ---------------

  @override
  void initState() {
    super.initState();

    _instituicaoController = TextEditingController();
    _disciplinaController = TextEditingController();

    _instituicaoController.addListener(_onAnyFieldChanged);
    _disciplinaController.addListener(_onAnyFieldChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initFromMode();
    });

    _scrollController = ScrollController();

    assert(() {
      widget.debugBindPendingStudentsSetter?.call((names) {
        if (!mounted) return;
        setState(() {
          _pendingNames = List<String>.from(names);
        });
        _markDirty();
      });
      return true;
    }());

    if (widget.debugInitialInstituicao != null) {
      _instituicaoController.text = widget.debugInitialInstituicao!;
    }
    if (widget.debugInitialSerie != null) {
      _selectedSerie = widget.debugInitialSerie;
    }
    if (widget.debugInitialLetra != null) {
      _selectedLetra = widget.debugInitialLetra;
    }
  }

  Future<void> _initFromMode() async {
    final turmaId = widget.turmaId;

    if (turmaId != null) {
      final turma = await _loadTurmaById(turmaId);
      if (!mounted) return;
      if (turma == null) {
        AppFeedback.show(context,
            message: 'Turma não encontrada.', type: FeedbackType.error);
        context.pop();
        return;
      }

      setState(() {
        _editingTurma = turma;
      });

      _prefillFromTurma(turma);

      // Normalize legacy serie values that are not valid categories.
      // Must happen BEFORE any await to avoid a rebuild with an invalid
      // dropdown value.
      if (_selectedSerie != null &&
          !_kValidCategories.contains(_selectedSerie)) {
        _selectedSerie = null;
      }

      // Normalize legacy letra values that are not valid types.
      if (_selectedLetra != null &&
          _selectedLetra != 'entrada' &&
          _selectedLetra != 'saida') {
        _selectedLetra = null;
      }

      await _loadAlunosAtivos();

      _captureInitialSnapshot();
    } else {
      setState(() {
        _ativa = true;
        _editingTurma = null;
      });

      _captureInitialSnapshot();
    }
  }

  Future<Turma?> _loadTurmaById(int id) async {
    final notifier = ref.read(turmaListProvider.notifier);
    try {
      await notifier.load();
    } catch (_) {}

    final async = ref.read(turmaListProvider);
    final turmas = async.asData?.value ?? const <Turma>[];
    for (final t in turmas) {
      if (t.id == id) return t;
    }
    final repo = ref.read(turmaRepositoryProvider);
    try {
      final fromDb = await repo.getById(id);
      if (fromDb != null) return fromDb;
    } catch (_) {}
    return null;
  }

  void _prefillFromTurma(Turma t) {
    final parsed = _parseTurmaNome(t.nome);
    _instituicaoController.text = parsed.instituicao;
    _disciplinaController.text = t.disciplina ?? '';

    final idx = t.anoLetivo - 1;
    if (idx >= 0 && idx < _series.length) {
      _selectedSerie = _series[idx];
    }

    if (parsed.letra != null && _letras.contains(parsed.letra)) {
      _selectedLetra = parsed.letra;
    }

    _ativa = t.ativa;
  }

  void _captureInitialSnapshot() {
    _initialSnapshot = _currentSnapshot();
    _dirty = false;
  }

  _TurmaSnapshot _currentSnapshot() {
    return _TurmaSnapshot(
      instituicao: _instituicaoController.text,
      disciplina: _disciplinaController.text,
      serie: _selectedSerie,
      letra: _selectedLetra,
      ativa: _ativa,
      pendingNames: List<String>.from(_pendingNames),
    );
  }

  void _onAnyFieldChanged() {
    final baseline = _initialSnapshot;
    if (baseline == null) return;

    final now = _currentSnapshot();
    final shouldBeDirty = now != baseline;
    if (shouldBeDirty == _dirty) return;

    if (!mounted) return;
    setState(() {
      _dirty = shouldBeDirty;
    });
  }

  void _markDirty() {
    if (_initialSnapshot == null) return;
    if (_dirty) return;
    if (!mounted) return;
    setState(() {
      _dirty = true;
    });
  }

  Future<bool> _confirmDiscardIfDirty() async {
    if (_saving) return false;
    if (!_dirty) return true;
    if (_dirtyDialogOpen) return false;

    _dirtyDialogOpen = true;
    final shouldLeave = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Alterações não salvas'),
          content: const Text(
            'Você editou algo e ainda não salvou. Quer sair mesmo assim?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Continuar editando'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Sair sem salvar'),
            ),
          ],
        );
      },
    );
    _dirtyDialogOpen = false;

    return shouldLeave == true;
  }

  // --------------- Legacy student methods (kept for _save compatibility) ---------------

  // ignore: unused_element
  Future<void> _maybePromptImportStudents() async {
    if (_importingStudents) return;

    final method = await showModalBottomSheet<_StudentAddMethod>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ListTile(
                  title: Text('Adicionar alunos'),
                  subtitle: Text('Escolha como importar os nomes'),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_camera),
                  title: const Text('Câmera'),
                  onTap: () => Navigator.of(ctx).pop(_StudentAddMethod.camera),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Galeria'),
                  onTap: () => Navigator.of(ctx).pop(_StudentAddMethod.gallery),
                ),
                ListTile(
                  leading: const Icon(Icons.keyboard_alt_outlined),
                  title: const Text('Digitar manualmente'),
                  subtitle: const Text('Adicionar um aluno no fim da lista'),
                  onTap: () => Navigator.of(ctx).pop(_StudentAddMethod.manual),
                ),
                ListTile(
                  leading: const Icon(Icons.close),
                  title: const Text('Agora não'),
                  onTap: () => Navigator.of(ctx).pop(null),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || method == null) return;

    if (method == _StudentAddMethod.manual) {
      _addManualStudentRow();
      return;
    }

    final source = method == _StudentAddMethod.camera
        ? _ImportSource.camera
        : _ImportSource.gallery;

    if (source == _ImportSource.camera) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          return AlertDialog(
            title: const Text('Dicas para uma foto melhor'),
            content: const Text(
              '• Enquadre só a lista de alunos (evite bordas/mesa)\n'
              '• Boa iluminação (evite sombras)\n'
              '• Segure firme e espere o foco\n'
              '• Texto reto e próximo (sem cortar nomes)\n',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Entendi'),
              ),
            ],
          );
        },
      );
      if (!mounted || proceed != true) return;
    }

    await _importStudentsFromImage(source: source);
  }

  void _addManualStudentRow() {
    setState(() {
      _pendingNames.add('');
      _shouldAutofocusPendingLast = true;
    });
    _markDirty();
  }

  Future<void> _importStudentsFromImage({required _ImportSource source}) async {
    if (_importingStudents) return;

    setState(() {
      _importingStudents = true;
    });

    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: source == _ImportSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        imageQuality: 90,
      );
      if (xfile == null) return;

      final inputImage = InputImage.fromFilePath(xfile.path);
      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final recognized = await recognizer.processImage(inputImage);
        final names = parseStudentNamesFromOcrText(recognized.text);
        if (!mounted) return;

        setState(() {
          final seen = _pendingNames.map((e) => e.toLowerCase()).toSet();
          for (final n in names) {
            final c = n.trim();
            if (c.isEmpty) continue;
            if (seen.add(c.toLowerCase())) _pendingNames.add(c);
          }
        });

        _markDirty();

        if (!mounted) return;
        if (names.isEmpty) {
          AppFeedback.show(context,
              message: 'Não consegui detectar nomes nessa imagem. Tente outra foto.',
              type: FeedbackType.warning);
        } else {
          AppFeedback.show(context,
              message: 'Detectei ${names.length} nome(s). Revise e toque em salvar.',
              type: FeedbackType.info);
        }
      } finally {
        await recognizer.close();
      }
    } catch (e) {
      if (!mounted) return;
      AppFeedback.show(context,
          message: 'Erro ao importar alunos: $e', type: FeedbackType.error);
    } finally {
      if (mounted) {
        setState(() {
          _importingStudents = false;
          _saving = false;
        });
      }
    }
  }

  Future<void> _loadAlunosAtivos() async {
    final turmaId = _editingTurma?.id;
    if (turmaId == null) return;

    setState(() => _loadingAlunos = true);
    try {
      final repo = ref.read(alunoRepositoryProvider);
      final alunos = await repo.getAllForTurma(turmaId, onlyActive: true);
      if (!mounted) return;
      setState(() {
        _alunosAtivos = alunos
            .where((a) => a.id != null)
            .map((a) => _AlunoRow(id: a.id!, nome: a.nome))
            .toList();
      });
    } finally {
      if (mounted) setState(() => _loadingAlunos = false);
    }
  }

  // ignore: unused_element
  void _removePendingName(int index) {
    if (index < 0 || index >= _pendingNames.length) return;

    final removedName = _pendingNames[index];

    setState(() => _pendingNames.removeAt(index));
    _markDirty();

    if (!mounted) return;
    AppFeedback.show(context,
        message: '"$removedName" removido.', type: FeedbackType.info);
  }

  // ignore: unused_element
  Future<void> _deactivateAluno({required int id, required String nome}) async {
    final repo = ref.read(alunoRepositoryProvider);
    await repo.deactivate(id);
    if (!mounted) return;
    setState(() {
      _alunosAtivos = _alunosAtivos.where((a) => a.id != id).toList();
    });
    _markDirty();

    _editedActiveStudentNames.remove(id);

    AppFeedback.show(context,
        message: '"$nome" foi para a lista de inativos.',
        type: FeedbackType.success);
  }

  // --------------- Dispose ---------------

  @override
  void dispose() {
    _instituicaoController.removeListener(_onAnyFieldChanged);
    _disciplinaController.removeListener(_onAnyFieldChanged);
    _instituicaoController.dispose();
    _disciplinaController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // --------------- Save (domain logic — NOT CHANGED) ---------------

  Future<void> _save() async {
    final formOk = _formKey.currentState?.validate() ?? false;
    final hasExistingTurmaInCreateFlow =
        (widget.turmaId == null) && (_editingTurma?.id != null);
    final editingExistingTurma = _editingTurma?.id != null;
    if (!formOk && !(hasExistingTurmaInCreateFlow || editingExistingTurma)) {
      return;
    }

    final anoLetivo = (_series.indexOf(_selectedSerie ?? '') + 1);

    final instituicao = _instituicaoController.text.trim();

    final displayNome = [
      instituicao,
      if (_selectedSerie != null && _selectedSerie!.isNotEmpty) _selectedSerie!,
      if (_selectedLetra != null && _selectedLetra!.isNotEmpty) _selectedLetra!,
    ].join(' ');

    final newTurma = Turma(
      id: _editingTurma?.id,
      nome: displayNome,
      disciplina: _disciplinaController.text.trim().isEmpty
          ? null
          : _disciplinaController.text.trim(),
      anoLetivo: (anoLetivo >= 1 && anoLetivo <= 10) ? anoLetivo : 1,
      ativa: _ativa,
      createdAt: _editingTurma?.createdAt,
      updatedAt: DateTime.now(),
    );

    final wasPreviouslyInactive = _editingTurma?.ativa == false;

    setState(() => _saving = true);
    try {
      final notifier = ref.read(turmaListProvider.notifier);

      final turmaExistsInDb = _editingTurma?.id != null;

      final cleanedPending = _pendingNames
          .map((e) => e.trim().replaceAll(RegExp(r'\s+'), ' '))
          .where((e) => e.isNotEmpty)
          .toList();

      // Re-validate inside save (matches original logic).
      final formOk = _formKey.currentState?.validate() ?? false;

      if (!turmaExistsInDb) {
        if (!formOk) return;

        final insertedId = await notifier.addWithStudentsAndReturnId(
          newTurma,
          cleanedPending,
          _editedActiveStudentNames,
        );
        if (!mounted) return;

        _editingTurma = Turma(
          id: insertedId,
          nome: newTurma.nome,
          disciplina: newTurma.disciplina,
          anoLetivo: newTurma.anoLetivo,
          ativa: newTurma.ativa,
          createdAt: newTurma.createdAt,
          updatedAt: newTurma.updatedAt,
        );
      } else {
        if (formOk) {
          await notifier.updateWithStudents(
            newTurma,
            cleanedPending,
            _editedActiveStudentNames,
          );
        } else {
          if ((cleanedPending.isEmpty) && _editedActiveStudentNames.isEmpty) {
            // Nothing to do.
          } else {
            final db = ref.read(dbProvider);
            final alunoRepo = ref.read(alunoRepositoryProvider);
            await db.transaction(() async {
              if (cleanedPending.isNotEmpty && _editingTurma?.id != null) {
                await alunoRepo.upsertManyByName(
                    _editingTurma!.id!, cleanedPending);
              }

              if (_editedActiveStudentNames.isNotEmpty) {
                for (final entry in _editedActiveStudentNames.entries) {
                  final idAluno = entry.key;
                  final trimmed =
                      entry.value.trim().replaceAll(RegExp(r'\s+'), ' ');
                  if (trimmed.isEmpty) continue;
                  await alunoRepo.updateAluno(id: idAluno, nome: trimmed);
                }
              }
            });

            await notifier.load();
          }
        }
      }

      _pendingNames.clear();
      _editedActiveStudentNames.clear();

      if (!mounted) return;

      _captureInitialSnapshot();

      if (wasPreviouslyInactive && newTurma.ativa == true) {
        if (mounted) {
          AppFeedback.show(context,
              message: 'Turma reativada com sucesso',
              type: FeedbackType.success);
        }
      } else {
        if (mounted) {
          AppFeedback.show(context,
              message: 'Turma salva com sucesso', type: FeedbackType.success);
        }
      }

      context.pop();
    } catch (e) {
      if (!mounted) return;
      AppFeedback.show(context,
          message: 'Erro ao salvar turma: $e', type: FeedbackType.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // --------------- Turma nome parser (legacy, kept for edit mode) ---------------

  _ParsedTurmaNome _parseTurmaNome(String nome) {
    final tokens =
        nome.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) {
      return const _ParsedTurmaNome(instituicao: '', letra: null);
    }

    String? letra;
    if (tokens.isNotEmpty) {
      final last = tokens.last.toUpperCase();
      if (_letras.contains(last)) {
        letra = last;
        tokens.removeLast();
      }
    }

    bool removedSerie = false;
    for (final serie in _series) {
      if (tokens.isEmpty) break;

      if (tokens.last.toLowerCase() == serie.toLowerCase()) {
        tokens.removeLast();
        removedSerie = true;
        break;
      }

      if (tokens.length >= 2 &&
          tokens[tokens.length - 2].toLowerCase() == serie.toLowerCase() &&
          tokens.last.toLowerCase() == 'ano') {
        tokens.removeRange(tokens.length - 2, tokens.length);
        removedSerie = true;
        break;
      }
    }

    if (!removedSerie &&
        tokens.isNotEmpty &&
        tokens.last.toLowerCase() == 'ano') {
      tokens.removeLast();
    }

    final instituicao = tokens.join(' ').trim();
    return _ParsedTurmaNome(instituicao: instituicao, letra: letra);
  }

  // --------------- Build (Lançamento UI) ---------------

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.turmaId != null;
    return PopScope(
      canPop: !_dirty,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        final ok = await _confirmDiscardIfDirty();
        if (!ok) return;
        if (!context.mounted) return;
        context.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(isEdit ? 'Editar lançamento' : 'Novo lançamento'),
        ),
        bottomNavigationBar: BottomActionArea(
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.save),
              label: const Text('Salvar lançamento'),
            ),
          ),
        ),
        body: AbsorbPointer(
          absorbing: _saving,
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  // ---- Título ----
                  TextFormField(
                    controller: _instituicaoController,
                    decoration: const InputDecoration(
                      labelText: 'Título do lançamento',
                    ),
                    textInputAction: TextInputAction.next,
                    validator: (v) {
                      final text = (v ?? '').trim();
                      if (text.isEmpty) return 'Informe o título do lançamento';
                      return null;
                    },
                    onChanged: (_) {
                      if (mounted) setState(() {});
                      _onAnyFieldChanged();
                    },
                  ),
                  const SizedBox(height: 12),

                  // ---- Categoria ----
                  DropdownButtonFormField<String>(
                    initialValue: _selectedSerie,
                    decoration: const InputDecoration(
                      labelText: 'Categoria',
                      hintText: 'Selecione uma categoria',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'alimentacao', child: Row(children: [Icon(Icons.restaurant), SizedBox(width: 8), Text('Alimentação')])),
                      DropdownMenuItem(value: 'transporte', child: Row(children: [Icon(Icons.directions_car), SizedBox(width: 8), Text('Transporte')])),
                      DropdownMenuItem(value: 'moradia', child: Row(children: [Icon(Icons.home), SizedBox(width: 8), Text('Moradia')])),
                      DropdownMenuItem(value: 'contas', child: Row(children: [Icon(Icons.receipt_long), SizedBox(width: 8), Text('Contas/Serviços')])),
                      DropdownMenuItem(value: 'saude', child: Row(children: [Icon(Icons.local_hospital), SizedBox(width: 8), Text('Saúde')])),
                      DropdownMenuItem(value: 'lazer', child: Row(children: [Icon(Icons.sports_esports), SizedBox(width: 8), Text('Lazer')])),
                      DropdownMenuItem(value: 'educacao', child: Row(children: [Icon(Icons.school), SizedBox(width: 8), Text('Educação')])),
                      DropdownMenuItem(value: 'assinaturas', child: Row(children: [Icon(Icons.subscriptions), SizedBox(width: 8), Text('Assinaturas')])),
                      DropdownMenuItem(value: 'compras', child: Row(children: [Icon(Icons.shopping_bag), SizedBox(width: 8), Text('Compras')])),
                      DropdownMenuItem(value: 'investimentos', child: Row(children: [Icon(Icons.trending_up), SizedBox(width: 8), Text('Investimentos')])),
                      DropdownMenuItem(value: 'outros', child: Row(children: [Icon(Icons.category), SizedBox(width: 8), Text('Outros')])),
                    ],
                    onChanged: (v) {
                      setState(() => _selectedSerie = v);
                      _onAnyFieldChanged();
                    },
                    validator: (v) => (v == null || v.isEmpty)
                        ? 'Selecione uma categoria'
                        : null,
                  ),
                  const SizedBox(height: 12),

                  // ---- Tipo (Entrada / Saída) ----
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Tipo',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Entrada'),
                          selected: _selectedLetra == 'entrada',
                          selectedColor:
                              Theme.of(context).colorScheme.primaryContainer,
                          onSelected: (_) {
                            setState(() => _selectedLetra = 'entrada');
                            _onAnyFieldChanged();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Saída'),
                          selected: _selectedLetra == 'saida',
                          selectedColor:
                              Theme.of(context).colorScheme.errorContainer,
                          onSelected: (_) {
                            setState(() => _selectedLetra = 'saida');
                            _onAnyFieldChanged();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // ---- Valor ----
                  TextFormField(
                    controller: _disciplinaController,
                    decoration: const InputDecoration(
                      labelText: 'Valor',
                      hintText: '0,00',
                      prefixText: 'R\$ ',
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    textInputAction: TextInputAction.done,
                    validator: (v) {
                      final text = (v ?? '').trim();
                      if (text.isEmpty) return 'Informe o valor';
                      final normalizado = _normalizeCurrencyPtBr(text);
                      final valor = _parseCurrencyPtBrToDouble(normalizado);
                      if (valor == null || valor <= 0) {
                        return 'Informe um valor maior que zero';
                      }
                      return null;
                    },
                    onChanged: (_) => _onAnyFieldChanged(),
                    onEditingComplete: () {
                      final normalizado =
                          _normalizeCurrencyPtBr(_disciplinaController.text);
                      if (normalizado.isNotEmpty) {
                        _disciplinaController.text = normalizado;
                        _disciplinaController.selection =
                            TextSelection.fromPosition(
                          TextPosition(offset: normalizado.length),
                        );
                      }
                    },
                    onFieldSubmitted: (_) {
                      final normalizado =
                          _normalizeCurrencyPtBr(_disciplinaController.text);
                      if (normalizado.isNotEmpty) {
                        _disciplinaController.text = normalizado;
                        _disciplinaController.selection =
                            TextSelection.fromPosition(
                          TextPosition(offset: normalizado.length),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// Supporting classes (kept for domain compatibility)
// ============================================================

class _TurmaSnapshot {
  final String instituicao;
  final String disciplina;
  final String? serie;
  final String? letra;
  final bool ativa;
  final List<String> pendingNames;

  const _TurmaSnapshot({
    required this.instituicao,
    required this.disciplina,
    required this.serie,
    required this.letra,
    required this.ativa,
    required this.pendingNames,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _TurmaSnapshot &&
        other.instituicao == instituicao &&
        other.disciplina == disciplina &&
        other.serie == serie &&
        other.letra == letra &&
        other.ativa == ativa &&
        _listEquals(other.pendingNames, pendingNames);
  }

  @override
  int get hashCode => Object.hash(
        instituicao,
        disciplina,
        serie,
        letra,
        ativa,
        Object.hashAll(pendingNames),
      );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class _AlunoRow {
  final int id;
  final String nome;
  const _AlunoRow({required this.id, required this.nome});
}

class _ParsedTurmaNome {
  final String instituicao;
  final String? letra;

  const _ParsedTurmaNome({required this.instituicao, required this.letra});
}

class _PendingStudentsEditor extends StatefulWidget {
  final List<String> names;
  final void Function(int index) onRemove;
  final void Function(int index, String value) onChanged;
  final bool autofocusLastEmpty;
  final VoidCallback? onAutofocusConsumed;

  const _PendingStudentsEditor({
    required this.names,
    required this.onRemove,
    required this.onChanged,
  });

  @override
  State<_PendingStudentsEditor> createState() => _PendingStudentsEditorState();
}

class _PendingStudentsEditorState extends State<_PendingStudentsEditor> {
  final Map<String, TextEditingController> _controllersByKey = {};
  final Map<String, FocusNode> _focusNodesByKey = {};
  final Map<String, GlobalKey> _itemKeys = {};
  late List<String> _rowKeys;

  @override
  void initState() {
    super.initState();
    _rowKeys = List<String>.generate(
        widget.names.length, (i) => _makeRowKey(widget.names[i], i));
    for (var i = 0; i < widget.names.length; i++) {
      final key = _rowKeys[i];
      _controllersByKey[key] = TextEditingController(text: widget.names[i]);
      _focusNodesByKey.putIfAbsent(key, () => FocusNode());
      _itemKeys.putIfAbsent(key, () => GlobalKey());
    }
  }

  String _makeRowKey(String name, int index) {
    return '${name.hashCode}::$index';
  }

  @override
  void didUpdateWidget(covariant _PendingStudentsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);

    final remainingControllers = <String, TextEditingController>{};
    final newKeys = <String>[];

    final byPosition = _rowKeys;
    for (var i = 0; i < widget.names.length; i++) {
      final name = widget.names[i];
      final key = (i < byPosition.length) ? byPosition[i] : null;
      final existing = (key != null) ? _controllersByKey[key] : null;

      final resolvedKey = key ?? _makeRowKey(name, i);
      newKeys.add(resolvedKey);

      if (existing != null) {
        if (existing.text != name) existing.text = name;
        remainingControllers[resolvedKey] = existing;
      } else {
        remainingControllers[resolvedKey] = TextEditingController(text: name);
        _focusNodesByKey.putIfAbsent(resolvedKey, () => FocusNode());
        _itemKeys.putIfAbsent(resolvedKey, () => GlobalKey());
      }
    }

    final newKeySet = newKeys.toSet();
    for (final entry in _controllersByKey.entries) {
      if (!newKeySet.contains(entry.key)) {
        entry.value.dispose();
        _focusNodesByKey[entry.key]?.dispose();
        _focusNodesByKey.remove(entry.key);
        _itemKeys.remove(entry.key);
      }
    }

    _controllersByKey
      ..clear()
      ..addAll(remainingControllers);
    _rowKeys = newKeys;
  }

  @override
  void dispose() {
    for (final c in _controllersByKey.values) {
      c.dispose();
    }
    for (final f in _focusNodesByKey.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focusIndex = (widget.autofocusLastEmpty &&
            widget.names.isNotEmpty &&
            widget.names.last.trim().isEmpty)
        ? widget.names.length - 1
        : null;

    if (focusIndex != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final targetKey = _rowKeys[focusIndex];
        final gk = _itemKeys[targetKey];
        try {
          if (gk != null && gk.currentContext != null) {
            await Scrollable.ensureVisible(
              gk.currentContext!,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          }
        } catch (_) {}

        final node = _focusNodesByKey[targetKey];
        if (node != null && mounted) {
          node.requestFocus();
        }

        widget.onAutofocusConsumed?.call();
      });
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: widget.names.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final rowKey = _rowKeys[index];
        final controller = _controllersByKey[rowKey]!;
        return Row(
          key: ValueKey(rowKey),
          children: [
            Expanded(
              key: _itemKeys[rowKey],
              child: TextField(
                controller: controller,
                autofocus: focusIndex == index,
                focusNode: _focusNodesByKey[rowKey],
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => widget.onChanged(index, v),
              ),
            ),
            IconButton(
              tooltip: 'Remover',
              icon: const Icon(Icons.close),
              onPressed: () {
                final removeIndex = index;
                setState(() {
                  if (removeIndex >= 0 && removeIndex < _rowKeys.length) {
                    final k = _rowKeys.removeAt(removeIndex);
                    final c = _controllersByKey.remove(k);
                    c?.dispose();
                    _focusNodesByKey[k]?.dispose();
                    _focusNodesByKey.remove(k);
                    _itemKeys.remove(k);
                  }
                });
                widget.onRemove(removeIndex);
              },
            ),
          ],
        );
      },
    );
  }
}
