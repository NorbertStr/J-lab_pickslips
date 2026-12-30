/// Zakładka Historia: zrobione lokacje wg dnia, godziny i pick slipu.
library;

import 'package:flutter/material.dart';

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

String _dayLabel(String key) {
  final now = DateTime.now();
  if (key == AppStore.dayKey(now)) return 'Dziś';
  if (key == AppStore.dayKey(DateTime(now.year, now.month, now.day - 1))) {
    return 'Wczoraj';
  }
  return _weekdays[DateTime.parse(key).weekday - 1];
}

String _dateLabel(String key) {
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
                      Text(_dayLabel(day), style: t.titleMedium),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(_dateLabel(day), style: t.bodyMedium),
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
              _SlipsCard(store: store, entries: entries),
            ],
          ],
        ),
      ),
    );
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
            title: Text(_dateLabel(days[i])),
            subtitle: Text(_dayLabel(days[i])),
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
                  for (final e in byHour[h]!)
                    ListTile(
                      dense: true,
                      leading: Text(_hm(e.time), style: t.bodyMedium),
                      title: Text(e.location,
                          style: t.titleSmall?.copyWith(fontFamily: 'monospace')),
                      subtitle: Text(
                          '${e.materialId}\nPick slip ${store.slipTitle(e.slipId)}'),
                      isThreeLine: true,
                      trailing: Text('${e.quantity} ${e.uom}', style: t.bodyMedium),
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
  const _SlipsCard({required this.store, required this.entries});
  final AppStore store;
  final List<HistoryEntry> entries;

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
                  '${_hm(s.value.first.time)}–${_hm(s.value.last.time)}'),
              trailing: IconButton(
                tooltip: 'Zmień numer pick slipu',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => editSlipNumber(context, store,
                    slipId: s.key,
                    current: store.slipTitleOrEmpty(s.key)),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
