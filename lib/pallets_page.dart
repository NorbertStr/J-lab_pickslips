/// Zakładka Palety oraz lista wyboru palety na ekranie kompletacji.
library;

import 'package:flutter/material.dart';

import 'models.dart';
import 'slip_number.dart';
import 'store.dart';

String _kg(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} kg';

/// Rozwijana lista: na którą paletę trafiają zaznaczane lokacje.
class PalletPicker extends StatelessWidget {
  const PalletPicker({super.key, required this.store});
  final AppStore store;

  static const _new = '__new__';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(children: [
          Icon(Icons.pallet, color: scheme.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: store.activePallet?.id ?? '',
                items: [
                  const DropdownMenuItem(value: '', child: Text('Bez palety')),
                  for (final p in store.pallets)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ),
                  const DropdownMenuItem(value: _new, child: Text('+ Nowa paleta')),
                ],
                onChanged: (v) {
                  if (v == _new) {
                    store.addPallet();
                  } else if (v != null) {
                    store.setActivePallet(v);
                  }
                },
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class PalletsPage extends StatelessWidget {
  const PalletsPage({super.key, required this.store});
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final hasSlip = store.lines.isNotEmpty;
    final pallets = store.pallets;
    final loose = store.itemsWithoutPallet;
    final older = store.olderPallets;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            FilledButton.icon(
              onPressed: hasSlip ? store.addPallet : null,
              icon: const Icon(Icons.add),
              label: const Text('Nowa paleta'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            ),
            const SizedBox(height: 12),
            if (!hasSlip)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Zaimportuj pick slip, żeby tworzyć palety.',
                    textAlign: TextAlign.center, style: t.bodyMedium),
              )
            else if (pallets.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Utwórz paletę, a lokacje zaznaczane w Kompletacji '
                  'będą na nią trafiać.',
                  textAlign: TextAlign.center,
                  style: t.bodyMedium,
                ),
              ),
            for (final p in pallets)
              _PalletCard(
                key: ValueKey(p.id),
                store: store,
                slipId: p.slipId,
                pallet: p,
                items: p.items,
              ),
            if (loose.isNotEmpty)
              _PalletCard(
                key: const ValueKey('loose'),
                store: store,
                slipId: store.slipId,
                pallet: null,
                items: loose,
              ),
            if (older.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Poprzednie pick slipy', style: t.titleMedium),
              const SizedBox(height: 8),
              for (final p in older)
                _PalletCard(
                  key: ValueKey(p.id),
                  store: store,
                  slipId: p.slipId,
                  pallet: p,
                  items: p.items,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Karta palety; [pallet] == null oznacza lokacje zrobione bez palety.
class _PalletCard extends StatelessWidget {
  const _PalletCard({
    super.key,
    required this.store,
    required this.slipId,
    required this.pallet,
    required this.items,
  });
  final AppStore store;
  final String slipId;
  final Pallet? pallet;
  final List<PalletItem> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final p = pallet;
    final isCurrent = slipId == store.slipId;
    final isActive = p != null && isCurrent && store.activePalletId == p.id;

    final products = store.palletProducts(items);
    final quantity = products.fold(0, (s, x) => s + x.quantity);
    final weights = products.map((x) => x.weight).whereType<double>().toList();
    final weight = weights.fold(0.0, (s, w) => s + w);
    final unknown = products.length - weights.length;
    final weightText = weights.isEmpty
        ? 'waga nieznana'
        : (unknown > 0 ? 'co najmniej ${_kg(weight)}' : _kg(weight));

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        initiallyExpanded: isActive,
        title: Text(p?.name ?? 'Bez palety',
            style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isCurrent) Text('Pick slip ${store.slipTitle(slipId)}'),
            if (items.isEmpty)
              const Text('Pusta')
            else
              Text('$quantity szt. · $weightText',
                  style: t.titleSmall?.copyWith(color: scheme.onSurface)),
            if (unknown > 0)
              Row(children: [
                Icon(Icons.warning_amber, size: 18, color: scheme.error),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Produkty bez znanej wagi: $unknown',
                      style: t.bodySmall?.copyWith(color: scheme.error)),
                ),
              ]),
            if (isActive)
              Text('Tu trafiają zaznaczane lokacje',
                  style: t.bodySmall?.copyWith(color: scheme.primary)),
          ],
        ),
        children: [
          for (final x in products) ..._product(context, x),
          if (p != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Wrap(children: [
                if (isCurrent && !isActive)
                  TextButton.icon(
                    onPressed: () => store.setActivePallet(p.id),
                    icon: const Icon(Icons.check),
                    label: const Text('Wybierz'),
                  ),
                TextButton.icon(
                  onPressed: () => editPalletName(context, store, p),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Zmień nazwę'),
                ),
                TextButton.icon(
                  onPressed: () => _delete(context, p, isCurrent),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Usuń'),
                ),
              ]),
            ),
        ],
      ),
    );
  }

  List<Widget> _product(BuildContext context, PalletProduct x) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final w = x.weight;
    final unit = x.product?.wagaKg;
    final name = x.product?.nazwa ?? '';
    return [
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(x.materialId,
                    style: t.titleSmall?.copyWith(
                        fontFamily: 'monospace', fontWeight: FontWeight.w700)),
                if (name.isNotEmpty) Text(name, style: t.bodySmall),
                if (unit == null)
                  Text('Brak wagi w bazie produktów',
                      style: t.bodySmall?.copyWith(color: scheme.error))
                else if (w == null)
                  Text('Nieznana jednostka – nie można policzyć wagi',
                      style: t.bodySmall?.copyWith(color: scheme.error))
                else
                  Text('karton: ${_kg(unit)}', style: t.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${x.quantity} szt.',
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            Text(w == null ? '? kg' : _kg(w), style: t.bodyMedium),
          ]),
        ]),
      ),
      for (final i in x.items)
        ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 16, right: 4),
          title: Text(i.location,
              style: t.bodyLarge?.copyWith(fontFamily: 'monospace')),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${i.quantity} ${i.uom}', style: t.bodyMedium),
            IconButton(
              tooltip: 'Przenieś na inną paletę',
              icon: const Icon(Icons.drive_file_move_outline),
              onPressed: () => _move(context, i),
            ),
          ]),
        ),
    ];
  }

  Future<void> _move(BuildContext context, PalletItem item) async {
    final targets =
        store.palletsOfSlip(slipId).where((x) => x.id != pallet?.id).toList();
    final canTakeOff = pallet != null && slipId == store.slipId;
    if (targets.isEmpty && !canTakeOff) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text('Nie ma innej palety. Najpierw utwórz nową.')));
      return;
    }
    // '' = zdjęcie z palety, null = anulowano
    final id = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Przenieś ${item.location}'),
        children: [
          for (final x in targets)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.pop(c, x.id),
              child: Text(x.name),
            ),
          if (canTakeOff)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.pop(c, ''),
              child: const Text('Bez palety'),
            ),
        ],
      ),
    );
    if (id == null) return;
    Pallet? target;
    for (final x in targets) {
      if (x.id == id) target = x;
    }
    store.moveItems(slipId, [item], target);
  }

  Future<void> _delete(BuildContext context, Pallet p, bool isCurrent) async {
    if (p.items.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Usunąć „${p.name}”?'),
          content: Text(isCurrent
              ? 'Lokacje z tej palety pozostaną zrobione i trafią do „Bez palety”.'
              : 'Zawartość tej palety zostanie usunięta na stałe.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Anuluj')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Usuń')),
          ],
        ),
      );
      if (ok != true) return;
    }
    store.deletePallet(p);
  }
}
