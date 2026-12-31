/// Formularz ręcznego dodania orderu do historii.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'history_page.dart' show dateLabel, dayLabel;
import 'models.dart';
import 'store.dart';

/// Dzień zapisanego orderu i funkcja cofająca zapis.
typedef ManualOrderResult = ({String day, VoidCallback undo});

const _maxLocations = 999;

/// Pola jednej lokacji w szczegółach.
class _Detail {
  _Detail({String location = '', String material = '', String quantity = ''})
      : location = TextEditingController(text: location),
        material = TextEditingController(text: material),
        quantity = TextEditingController(text: quantity);

  final TextEditingController location;
  final TextEditingController material;
  final TextEditingController quantity;

  void dispose() {
    location.dispose();
    material.dispose();
    quantity.dispose();
  }
}

class ManualOrderPage extends StatefulWidget {
  const ManualOrderPage(
      {super.key, required this.store, required this.day, this.id});
  final AppStore store;

  /// Dzień otwarty w Historii (RRRR-MM-DD).
  final String day;

  /// Edytowany order; null = nowy.
  final String? id;

  @override
  State<ManualOrderPage> createState() => _ManualOrderPageState();
}

class _ManualOrderPageState extends State<ManualOrderPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _count = TextEditingController();
  final _pieces = TextEditingController();
  final _details = <_Detail>[];
  late DateTime _day;
  late TimeOfDay _from;
  late TimeOfDay _to;
  String? _timeError;

  @override
  void initState() {
    super.initState();
    _day = DateTime.parse(widget.day);
    _from = _to = TimeOfDay.now();
    final id = widget.id;
    final order = id == null ? null : widget.store.manualOrder(id);
    if (id == null || order == null) return;

    _day = DateTime(order.from.year, order.from.month, order.from.day);
    _from = TimeOfDay.fromDateTime(order.from);
    _to = TimeOfDay.fromDateTime(order.to);
    _title.text = widget.store.slipTitleOrEmpty(id);
    final entries =
        widget.store.historyOf(widget.day).where((e) => e.slipId == id).toList();
    if (entries.any((e) => e.location.isNotEmpty)) {
      for (final e in entries) {
        _details.add(_Detail(
          location: e.location,
          material: e.materialId,
          quantity: e.quantity == 0 ? '' : '${e.quantity}',
        ));
      }
    } else {
      _count.text = '${entries.length}';
      final sum = entries.fold(0, (s, e) => s + e.quantity);
      if (sum > 0) _pieces.text = '$sum';
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _count.dispose();
    _pieces.dispose();
    for (final d in _details) {
      d.dispose();
    }
    super.dispose();
  }

  DateTime _at(TimeOfDay t) =>
      DateTime(_day.year, _day.month, _day.day, t.hour, t.minute);

  void _shiftDay(int by) =>
      setState(() => _day = DateTime(_day.year, _day.month, _day.day + by));

  Future<void> _pickTime(bool from) async {
    final t = await showTimePicker(
      context: context,
      initialTime: from ? _from : _to,
      helpText: from ? 'Początek' : 'Koniec',
      cancelText: 'Anuluj',
      confirmText: 'OK',
      hourLabelText: 'Godzina',
      minuteLabelText: 'Minuta',
      errorInvalidText: 'Niepoprawna godzina',
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (t == null || !mounted) return;
    setState(() {
      if (from) {
        _from = t;
        // Koniec nie może wypaść przed początkiem.
        if (_at(_to).isBefore(_at(_from))) _to = t;
      } else {
        _to = t;
      }
      _timeError = null;
    });
  }

  void _removeDetail(_Detail d) {
    setState(() => _details.remove(d));
    // Pola są jeszcze w drzewie do końca tej klatki.
    WidgetsBinding.instance.addPostFrameCallback((_) => d.dispose());
  }

  void _save() {
    final valid = _form.currentState!.validate();
    final from = _at(_from);
    final to = _at(_to);
    if (to.isBefore(from)) {
      setState(() => _timeError = 'Koniec jest wcześniej niż początek');
      return;
    }
    if (!valid) {
      // Błędne pole może być w zwiniętych szczegółach.
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text('Uzupełnij pola zaznaczone na czerwono')));
      return;
    }

    final List<ManualPick> picks;
    if (_details.isNotEmpty) {
      picks = [
        for (final d in _details)
          (
            location: d.location.text.trim().toUpperCase(),
            materialId: d.material.text.trim().toUpperCase(),
            quantity: int.tryParse(d.quantity.text) ?? 0,
          ),
      ];
    } else {
      final n = int.parse(_count.text);
      final sum = int.tryParse(_pieces.text) ?? 0;
      // Sztuki dzielimy równo między lokacje, resztę dostają pierwsze.
      picks = [
        for (var i = 0; i < n; i++)
          (
            location: '',
            materialId: '',
            quantity: sum ~/ n + (i < sum % n ? 1 : 0),
          ),
      ];
    }
    final undo = widget.store.saveManualOrder(
      id: widget.id,
      title: _title.text.trim(),
      from: from,
      to: to,
      picks: picks,
    );
    Navigator.pop<ManualOrderResult>(
        context, (day: AppStore.dayKey(from), undo: undo));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final key = AppStore.dayKey(_day);
    final isToday = key.compareTo(AppStore.dayKey(DateTime.now())) >= 0;
    final hasDetails = _details.isNotEmpty;
    final digits = [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ];

    Widget timeButton(String label, TimeOfDay time, bool from) => Expanded(
          child: OutlinedButton(
            onPressed: () => _pickTime(from),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
            child: Text('$label  ${time.hour.toString().padLeft(2, '0')}:'
                '${time.minute.toString().padLeft(2, '0')}'),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.id == null ? 'Dodaj ręcznie' : 'Edytuj order'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _save, child: const Text('Zapisz')),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            // Zwykła kolumna: walidacja musi objąć też pola poza ekranem.
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _title,
                    decoration: const InputDecoration(
                      labelText: 'Numer pick slipu',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Wpisz numer' : null,
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    IconButton(
                      tooltip: 'Wcześniejszy dzień',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => _shiftDay(-1),
                    ),
                    Expanded(
                      child: Text('${dayLabel(key)}, ${dateLabel(key)}',
                          textAlign: TextAlign.center, style: t.titleSmall),
                    ),
                    IconButton(
                      tooltip: 'Późniejszy dzień',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: isToday ? null : () => _shiftDay(1),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    timeButton('Od', _from, true),
                    const SizedBox(width: 12),
                    timeButton('Do', _to, false),
                  ]),
                  if (_timeError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(_timeError!,
                          style: t.bodySmall?.copyWith(color: scheme.error)),
                    ),
                  const SizedBox(height: 16),
                  if (!hasDetails)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _count,
                            keyboardType: TextInputType.number,
                            inputFormatters: digits,
                            decoration: const InputDecoration(
                              labelText: 'Liczba lokacji',
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              final n = int.tryParse(v ?? '') ?? 0;
                              if (n < 1) return 'Wpisz liczbę';
                              if (n > _maxLocations) return 'Najwyżej $_maxLocations';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _pieces,
                            keyboardType: TextInputType.number,
                            inputFormatters: digits,
                            decoration: const InputDecoration(
                              labelText: 'Sztuki',
                              helperText: 'Opcjonalnie',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  ExpansionTile(
                    initiallyExpanded: hasDetails,
                    maintainState: true,
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: Text(hasDetails
                        ? 'Szczegóły (${_details.length})'
                        : 'Szczegóły'),
                    subtitle: Text(hasDetails
                        ? 'Lokacje i sztuki są liczone z tej listy'
                        : 'Opcjonalnie: konkretne lokacje i produkty'),
                    children: [
                      for (final d in _details)
                        _DetailFields(
                          key: ObjectKey(d),
                          detail: d,
                          digits: digits,
                          onRemove: () => _removeDetail(d),
                        ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _details.length < _maxLocations
                              ? () => setState(() => _details.add(_Detail()))
                              : null,
                          icon: const Icon(Icons.add),
                          label: const Text('Dodaj lokację'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailFields extends StatelessWidget {
  const _DetailFields({
    super.key,
    required this.detail,
    required this.digits,
    required this.onRemove,
  });
  final _Detail detail;
  final List<TextInputFormatter> digits;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 3,
            child: TextFormField(
              controller: detail.location,
              textCapitalization: TextCapitalization.characters,
              decoration: deco('Lokacja'),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Wpisz lokację' : null,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextFormField(
              controller: detail.quantity,
              keyboardType: TextInputType.number,
              inputFormatters: digits,
              decoration: deco('Sztuki'),
            ),
          ),
          IconButton(
            tooltip: 'Usuń lokację',
            icon: const Icon(Icons.close),
            onPressed: onRemove,
          ),
        ]),
        const SizedBox(height: 8),
        TextFormField(
          controller: detail.material,
          textCapitalization: TextCapitalization.characters,
          decoration: deco('Material ID (opcjonalnie)'),
        ),
      ]),
    );
  }
}
