import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:educa_plus/ui/feedback/app_feedback.dart';

class GastoFormScreen extends StatefulWidget {
  const GastoFormScreen({super.key});

  @override
  State<GastoFormScreen> createState() => _GastoFormScreenState();
}

class _GastoFormScreenState extends State<GastoFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _descricaoController = TextEditingController();
  final _valorController = TextEditingController();
  String _categoria = 'Outros';
  DateTime _data = DateTime.now();
  bool _recorrente = false;

  static const List<String> categoriasPadrao = [
    'Alimentação',
    'Transporte',
    'Moradia',
    'Entretenimento',
    'Saúde',
    'Educação',
    'Assinaturas',
    'Compras',
    'Investimentos',
    'Outros',
  ];

  @override
  void dispose() {
    _descricaoController.dispose();
    _valorController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _data = picked);
    }
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;

    // TODO: wire to transaction repository/provider

    AppFeedback.success(context, 'Gasto salvo com sucesso');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final dateLabel = DateFormat.yMMMMd('pt_BR').format(_data);

    return Scaffold(
      appBar: AppBar(title: const Text('Novo Gasto')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _descricaoController,
                  decoration: const InputDecoration(labelText: 'Descrição'),
                  validator: (v) => (v?.trim().isEmpty ?? true) ? 'Descrição é obrigatória' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _valorController,
                  decoration: const InputDecoration(labelText: 'Valor'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'Valor é obrigatório';
                    final parsed = double.tryParse(v.replaceAll(',', '.'));
                    if (parsed == null) return 'Valor inválido';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _categoria,
                      icon: const Icon(Icons.category),
                      items: categoriasPadrao.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                      onChanged: (v) => setState(() => _categoria = v ?? 'Outros'),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Data'),
                  subtitle: Text(dateLabel),
                  trailing: IconButton(
                    icon: const Icon(Icons.calendar_today),
                    onPressed: _pickDate,
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  value: _recorrente,
                  onChanged: (v) => setState(() => _recorrente = v),
                  title: const Text('Gasto recorrente'),
                  subtitle: const Text('Repetir mensalmente'),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _save,
                    child: const Text('Salvar Gasto'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
