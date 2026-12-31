/// Zakładka Historia: zrobione lokacje wg dnia, godziny i pick slipu.
library;

import 'package:flutter/material.dart';

import 'manual_order_page.dart';
import 'models.dart';
import 'slip_number.dart';
import 'store.dart';

const _weekdays = [
  'poniedziałek', 'wtorek', 'środa', 'czwartek', 'piątek', 'sobota', 'niedziela',
];
const _months = [
  'stycznia', 'lutego', 'marca', 'kwietnia', 'maja', 'czerwca', 'lipca',
  'sierpnia', 'września', 'października', 'listopada', 'grudnia',
];

String _two(int n) => n.toString().padLeft(2, '0');
String _hm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

String dayLabel(String key) {
  final now = DateTime.now();
  if (key == AppStore.dayKey(now)) return 'Dziś';
  if (key == AppStore.dayKey(DateTime(now.year, now.month, now.day - 1))) {
    return 'Wczoraj';
  }
  return _weekdays[DateTime.parse(key).weekday - 1];
}

String dateLabel(String key) {
  final d = DateTime.parse(key);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

String _locations(int n) {
  if (n == 1) return '1 lokacja';
  final d = n % 10, h = n % 100;
  final few = d >= 2 && d <= 4 && !(h >= 12 && h <= 14);
  return '$n ${few ? 'lokacje' : 'lokacji'}';
}

/// Suma sztuk z podanych wpisów.
int _pieces(List<HistoryEntry> entries) =>
    entries.fold(0, (s, e) => s + e.quantity);

/// Grupuje wpisy wg pick slipu, z zachowaniem kolejności.
Map<String, List<HistoryEntry>> _bySlip(List<HistoryEntry> entries) {
  final m = <String, List<HistoryEntry>>{};
  for (final e in entries) {
    m.putIfAbsent(e.slipId, () => []).add(e);
  }
  return m;
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.store});
  final AppStore store;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  /// Wybrany dzień; null = dziś.
  String? _day;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final today = AppStore.dayKey(DateTime.now());
    // Dzień dzisiejszy jest na liście zawsze, nawet pusty.
    final days = {today, ...store.historyDays}.toList()
      ..sort((a, b) => b.compareTo(a));
    final day = days.contains(_day) ? _day! : today;
    final i = days.indexOf(day);
    final entries = store.historyOf(day);
    final t = Theme.of(context).textTheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            Row(children: [
              IconButton(
                tooltip: 'Wcześniejszy dzień',
                icon: const Icon(Icons.chevron_left),
                onPressed: i < days.length - 1
                    ? () => setState(() => _day = days[i + 1])
                    : null,
              ),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _pickDay(days, day),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(children: [
                      Text(dayLabel(day), style: t.titleMedium),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(dateLabel(day), style: t.bodyMedium),
                          const Icon(Icons.arrow_drop_down, size: 20),
                        ],
                      ),
                    ]),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Późniejszy dzień',
                icon: const Icon(Icons.chevron_right),
                onPressed:
                    i > 0 ? () => setState(() => _day = days[i - 1]) : null,
              ),
            ]),
            const SizedBox(height: 8),
            // Kliknięcie zapisuje bieżącą godzinę, więc licznik jest tylko dziś.
            if (day == today) _TapCard(store: store),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _editManual(day),
                icon: const Icon(Icons.playlist_add),
                label: const Text('Dodaj cały order'),
              ),
            ),
            const SizedBox(height: 12),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Brak zrobionych lokacji w tym dniu.\n'
                  'Lokacja pojawi się tutaj po zaznaczeniu jej w Kompletacji.',
                  textAlign: TextAlign.center,
                  style: t.bodyMedium,
                ),
              )
            else ...[
              _SummaryCard(entries: entries),
              const SizedBox(height: 12),
              _HoursCard(key: ValueKey(day), store: store, entries: entries),
              const SizedBox(height: 12),
              _SlipsCard(
                store: store,
                entries: entries,
                onEditManual: (id) => _editManual(day, id: id),
                onDelete: (id) => _delete(id, day),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Formularz orderu ręcznego: nowy albo edycja [id].
  Future<void> _editManual(String day, {String? id}) async {
    final result = await Navigator.of(context).push<ManualOrderResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ManualOrderPage(store: widget.store, day: day, id: id),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _day = result.day);
    _undoSnack(id == null ? 'Dodano do historii' : 'Zapisano zmiany', result.undo);
  }

  Future<void> _delete(String id, String day) async {
    final store = widget.store;
    final manual = store.manualOrder(id) != null || AppStore.isTapOrder(id);
    final n = store.historyOf(day).where((e) => e.slipId == id).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Usunąć ${store.slipTitle(id)} z historii?'),
        content: Text('Z tego dnia zniknie: ${_locations(n)}.'
            '${manual ? '' : ' Zaznaczenia w Kompletacji i palety zostaną.'}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Anuluj')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: const Text('Usuń')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _undoSnack('Usunięto z historii', store.deleteFromHistory(id, day));
  }

  void _undoSnack(String message, VoidCallback undo) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 8),
        showCloseIcon: true,
        action: SnackBarAction(label: 'Cofnij', onPressed: undo),
      ));
  }

  Future<void> _pickDay(List<String> days, String selected) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: days.length,
          itemBuilder: (c, i) => ListTile(
            selected: days[i] == selected,
            title: Text(dateLabel(days[i])),
            subtitle: Text(dayLabel(days[i])),
            trailing: Text(_locations(widget.store.historyOf(days[i]).length),
                style: Theme.of(c).textTheme.titleSmall),
            onTap: () => Navigator.pop(c, days[i]),
          ),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }
}

/// Licznik: jedno kliknięcie = jeden pick z bieżącą godziną.
class _TapCard extends StatelessWidget {
  const _TapCard({required this.store});
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final id = store.tapOrderId;
    final count = store.tapCount;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Text(
                  id == null
                      ? 'Mały order'
                      : '${store.slipTitle(id)}: $count',
                  style: t.titleMedium,
                ),
              ),
              if (id != null)
                IconButton(
                  tooltip: 'Zmień numer',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => editSlipNumber(context, store,
                      slipId: id, current: store.slipTitleOrEmpty(id)),
                ),
            ]),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: store.addTap,
              icon: const Icon(Icons.add),
              label: const Text('1 pick'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 64),
                textStyle: t.titleLarge,
              ),
            ),
            if (id != null)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: count > 0 ? store.undoTap : null,
                    icon: const Icon(Icons.undo),
                    label: const Text('Cofnij pick'),
                  ),
                  TextButton.icon(
                    onPressed: count > 0 ? store.finishTapOrder : null,
                    icon: const Icon(Icons.check),
                    label: const Text('Zakończ'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.entries});
  final List<HistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // Średnia liczona tylko z godzin, w których coś zrobiono (bez przerw).
    final activeHours = {for (final e in entries) e.time.hour}.length;
    final avg = entries.length / activeHours;
    final avgText = avg == avg.roundToDouble()
        ? '${avg.round()}'
        : avg.toStringAsFixed(1).replaceAll('.', ',');
    final pieces = _pieces(entries);

    Widget stat(String value, String label) => Expanded(
          child: Column(children: [
            Text(value,
                style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text(label,
                textAlign: TextAlign.center,
                style: t.bodySmall?.copyWith(color: muted)),
          ]),
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            stat('${entries.length}', 'lokacje'),
            stat(avgText, 'lokacji na godzinę'),
            stat('$pieces', 'sztuki'),
          ],
        ),
      ),
    );
  }
}

class _HoursCard extends StatelessWidget {
  const _HoursCard({super.key, required this.store, required this.entries});
  final AppStore store;
  final List<HistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final byHour = <int, List<HistoryEntry>>{};
    for (final e in entries) {
      byHour.putIfAbsent(e.time.hour, () => []).add(e);
    }
    final hours = byHour.keys.toList()..sort();
    final max = byHour.values.fold(1, (m, l) => l.length > m ? l.length : m);

    Widget header(int h, int count, int pieces) => Row(children: [
          SizedBox(
            width: 100,
            child: Text('${_two(h)}:00–${_two((h + 1) % 24)}:00',
                style: t.bodyMedium),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: count / max, minHeight: 10),
            ),
          ),
          SizedBox(
            width: 76,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('$count lok.',
                    style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Text('$pieces szt.', style: t.bodyMedium),
              ],
            ),
          ),
        ]);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text('Lokacje i sztuki w godzinach', style: t.titleMedium),
          ),
          // Także puste godziny w środku dnia, żeby było widać przerwy.
          for (var h = hours.first; h <= hours.last; h++)
            if (byHour[h] == null)
              ListTile(
                title: header(h, 0, 0),
                trailing: const SizedBox(width: 24),
              )
            else
              ExpansionTile(
                key: ValueKey(h),
                shape: const Border(),
                title: header(h, byHour[h]!.length, _pieces(byHour[h]!)),
                subtitle: Text(
                  'Pick slip: ${_bySlip(byHour[h]!).entries.map((s) => '${store.slipTitle(s.key)} (${s.value.length})').join(', ')}',
                  style: t.bodySmall?.copyWith(color: muted),
                ),
                children: [
                  for (final s in _bySlip(byHour[h]!
                          .where((e) => e.location.isEmpty)
                          .toList())
                      .entries)
                    ListTile(
                      dense: true,
                      title: Text('${_locations(s.value.length)} bez szczegółów',
                          style: t.titleSmall),
                      subtitle: Text(
                          'Pick slip ${store.slipTitle(s.key)} · dodane ręcznie'),
                      trailing: _pieces(s.value) == 0
                          ? null
                          : Text('${_pieces(s.value)} szt.', style: t.bodyMedium),
                    ),
                  for (final e in byHour[h]!.where((e) => e.location.isNotEmpty))
                    ListTile(
                      dense: true,
                      leading: Text(_hm(e.time), style: t.bodyMedium),
                      title: Text(e.location,
                          style: t.titleSmall?.copyWith(fontFamily: 'monospace')),
                      subtitle: Text([
                        if (e.materialId.isNotEmpty) e.materialId,
                        'Pick slip ${store.slipTitle(e.slipId)}',
                      ].join('\n')),
                      isThreeLine: e.materialId.isNotEmpty,
                      trailing: e.quantity == 0
                          ? null
                          : Text('${e.quantity} ${e.uom}', style: t.bodyMedium),
                    ),
                ],
              ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _SlipsCard extends StatelessWidget {
  const _SlipsCard({
    required this.store,
    required this.entries,
    required this.onEditManual,
    required this.onDelete,
  });
  final AppStore store;
  final List<HistoryEntry> entries;
  final ValueChanged<String> onEditManual;
  final ValueChanged<String> onDelete;

  /// Dla orderu ręcznego – godziny z formularza, inaczej z wpisów.
  String _hours(String id, List<HistoryEntry> list) {
    final m = store.manualOrder(id);
    return m == null
        ? '${_hm(list.first.time)}–${_hm(list.last.time)}'
            '${AppStore.isTapOrder(id) ? ' · dodane ręcznie' : ''}'
        : '${_hm(m.from)}–${_hm(m.to)} · dodane ręcznie';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text('Pick slipy z tego dnia', style: t.titleMedium),
          ),
          for (final s in _bySlip(entries).entries)
            ListTile(
              title: Text(store.slipTitle(s.key), style: t.titleMedium),
              subtitle: Text('${_locations(s.value.length)} · ${_pieces(s.value)} szt. · '
                  '${_hours(s.key, s.value)}'),
              contentPadding: const EdgeInsets.only(left: 16, right: 4),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: store.manualOrder(s.key) == null
                      ? 'Zmień numer pick slipu'
                      : 'Edytuj order',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () {
                    if (store.manualOrder(s.key) == null) {
                      editSlipNumber(context, store,
                          slipId: s.key, current: store.slipTitleOrEmpty(s.key));
                    } else {
                      onEditManual(s.key);
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Usuń z historii',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => onDelete(s.key),
                ),
              ]),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
