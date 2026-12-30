/// Okno zmiany numeru pick slipu (bieżącego lub z historii).
library;

import 'package:flutter/material.dart';

import 'store.dart';

Future<void> editSlipNumber(
  BuildContext context,
  AppStore store, {
  required String slipId,
  required String current,
}) async {
  final value = await showDialog<String>(
    context: context,
    builder: (_) => _SlipNumberDialog(initial: current),
  );
  if (value != null) store.renameSlip(slipId, value);
}

class _SlipNumberDialog extends StatefulWidget {
  const _SlipNumberDialog({required this.initial});
  final String initial;

  @override
  State<_SlipNumberDialog> createState() => _SlipNumberDialogState();
}

class _SlipNumberDialogState extends State<_SlipNumberDialog> {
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
      setState(() => _error = 'Wpisz numer');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Numer pick slipu'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: 'Numer',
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
