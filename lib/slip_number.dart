/// Okna zmiany numeru pick slipu i nazwy palety.
library;

import 'package:flutter/material.dart';

import 'models.dart';
import 'store.dart';

Future<void> editSlipNumber(
  BuildContext context,
  AppStore store, {
  required String slipId,
  required String current,
}) async {
  final value = await showDialog<String>(
    context: context,
    builder: (_) => _TextDialog(
        title: 'Numer pick slipu', label: 'Numer', initial: current),
  );
  if (value != null) store.renameSlip(slipId, value);
}

Future<void> editPalletName(
    BuildContext context, AppStore store, Pallet pallet) async {
  final value = await showDialog<String>(
    context: context,
    builder: (_) => _TextDialog(
        title: 'Nazwa palety', label: 'Nazwa', initial: pallet.name),
  );
  if (value != null) store.renamePallet(pallet, value);
}

class _TextDialog extends StatefulWidget {
  const _TextDialog(
      {required this.title, required this.label, required this.initial});
  final String title;
  final String label;
  final String initial;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _ctrl.text.trim();
    if (v.isEmpty) {
      setState(() => _error = 'To pole nie może być puste');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: widget.label,
          errorText: _error,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Anuluj')),
        FilledButton(onPressed: _submit, child: const Text('Zapisz')),
      ],
    );
  }
}
