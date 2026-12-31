/// Stan aplikacji: bieżący pick slip, baza produktów, postęp. Zapis lokalny.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'importer.dart';
import 'models.dart';

class Progress {
  const Progress(this.done, this.total);
  final int done;
  final int total;
  int get left => total - done;
  double get ratio => total == 0 ? 0 : done / total;
}

class AppStore extends ChangeNotifier {
  static const _kState = 'pick_slip_state_v1';
  static const _kProducts = 'products_db_v1';
  static const _kPallets = 'pallets_v1';
  static const _kHistoryDay = 'history_day_v1_'; // + RRRR-MM-DD
  static const _kHistorySlips = 'history_slips_v1';
  static const _kManual = 'history_manual_v1';
  static const _kTapOrder = 'tap_order_v1'; // „dzień|id”

  /// Tyle ostatnich dni z wpisami trzymamy (limit pamięci przeglądarki).
  static const _maxHistoryDays = 200;

  /// Tyle najnowszych palet pamiętamy (razem z poprzednimi pick slipami).
  static const _maxPallets = 150;

  String title = '';

  /// Wewnętrzny identyfikator bieżącego pick slipu (łączy go z historią).
  String slipId = '';
  List<PickLine> lines = [];
  final Map<String, Product> products = {};

  /// Historia zrobionych lokacji: dzień (RRRR-MM-DD) → wpisy.
  final Map<String, List<HistoryEntry>> _history = {};

  /// Ordery dodane ręcznie: slipId → godziny.
  final Map<String, ManualOrder> _manual = {};

  /// Order liczony przyciskiem „+1 pick” i dzień, w którym powstał.
  String _tapOrderId = '';
  String _tapOrderDay = '';

  /// Wszystkie palety, w kolejności utworzenia.
  final List<Pallet> _pallets = [];

  /// Paleta, na którą trafiają zaznaczane lokacje ('' = bez palety).
  String activePalletId = '';

  /// Numery pick slipów z historii: slipId → numer.
  final Map<String, String> _slipTitles = {};
  SortMode sort = SortMode.bySum;
  bool hideDone = false;

  /// Produkty z zakładki „Własne”, w kolejności użytkownika (Material ID).
  List<String> customOrder = [];

  /// Tryb edycji zakładki „Własne” (nie jest zapisywany).
  bool editing = false;
  String query = '';

  SharedPreferences? _prefs;

  // ------------------------------------------------------------ trwałość

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final s = _prefs!.getString(_kState);
    if (s != null) {
      try {
        final j = jsonDecode(s) as Map<String, dynamic>;
        title = j['title'] as String? ?? '';
        slipId = j['slipId'] as String? ?? '';
        activePalletId = j['activePallet'] as String? ?? '';
        sort = SortMode.values[(j['sort'] as int?) ?? 0];
        hideDone = j['hideDone'] as bool? ?? false;
        lines = [
          for (final l in (j['lines'] as List? ?? []))
            PickLine.fromJson(l as Map<String, dynamic>),
        ];
        customOrder = List<String>.from(j['custom'] as List? ?? const []);
      } catch (_) {/* uszkodzony zapis – start od zera */}
    }
    final p = _prefs!.getString(_kProducts);
    if (p != null) {
      try {
        for (final e in (jsonDecode(p) as List)) {
          final prod = Product.fromJson(e as Map<String, dynamic>);
          products[prod.materialId] = prod;
        }
      } catch (_) {}
    }
    if (lines.isNotEmpty && slipId.isEmpty) slipId = _newSlipId();
    _loadHistory();
    _loadPallets();
  }

  void _loadPallets() {
    final s = _prefs!.getString(_kPallets);
    if (s != null) {
      try {
        _pallets.addAll([
          for (final p in (jsonDecode(s) as List))
            Pallet.fromJson(p as Map<String, dynamic>),
        ]);
      } catch (_) {}
    }
    if (activePallet == null) activePalletId = '';
  }

  void _savePallets() {
    // Najstarsze palety z poprzednich pick slipów odpadają po przekroczeniu limitu.
    while (_pallets.length > _maxPallets) {
      final i = _pallets.indexWhere((p) => p.slipId != slipId);
      if (i < 0) break;
      _pallets.removeAt(i);
    }
    _prefs?.setString(
        _kPallets, jsonEncode([for (final p in _pallets) p.toJson()]));
  }

  /// Zapamiętuje numer bieżącego pick slipu dla historii i palet.
  void _rememberSlipTitle() {
    if (_slipTitles[slipId] == title) return;
    _slipTitles[slipId] = title;
    _saveSlipTitles();
  }

  void _loadHistory() {
    final prefs = _prefs!;
    final titles = prefs.getString(_kHistorySlips);
    if (titles != null) {
      try {
        (jsonDecode(titles) as Map<String, dynamic>)
            .forEach((id, t) => _slipTitles[id] = '$t');
      } catch (_) {}
    }
    final tap = (prefs.getString(_kTapOrder) ?? '').split('|');
    if (tap.length == 2) {
      _tapOrderDay = tap[0];
      _tapOrderId = tap[1];
    }
    final manual = prefs.getString(_kManual);
    if (manual != null) {
      try {
        (jsonDecode(manual) as Map<String, dynamic>).forEach((id, m) =>
            _manual[id] = ManualOrder.fromJson(m as Map<String, dynamic>));
      } catch (_) {}
    }
    final keys = prefs.getKeys().where((k) => k.startsWith(_kHistoryDay)).toList()
      ..sort((a, b) => b.compareTo(a));
    for (final k in keys.skip(_maxHistoryDays)) {
      prefs.remove(k);
    }
    for (final k in keys.take(_maxHistoryDays)) {
      final entries = <HistoryEntry>[];
      for (final row in (prefs.getString(k) ?? '').split('\n')) {
        final e = HistoryEntry.decode(row);
        if (e != null) entries.add(e);
      }
      if (entries.isNotEmpty) _history[k.substring(_kHistoryDay.length)] = entries;
    }
  }

  void _saveHistoryDay(String day) {
    final entries = _history[day];
    if (entries == null || entries.isEmpty) {
      _history.remove(day);
      _prefs?.remove('$_kHistoryDay$day');
    } else {
      _prefs?.setString(
          '$_kHistoryDay$day', entries.map((e) => e.encode()).join('\n'));
    }
  }

  void _saveSlipTitles() =>
      _prefs?.setString(_kHistorySlips, jsonEncode(_slipTitles));

  void _saveManual() => _prefs?.setString(
      _kManual,
      jsonEncode({for (final e in _manual.entries) e.key: e.value.toJson()}));

  static String _newSlipId() =>
      'S${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';

  void _save() {
    _prefs?.setString(
      _kState,
      jsonEncode({
        'title': title,
        'slipId': slipId,
        'activePallet': activePalletId,
        'sort': sort.index,
        'hideDone': hideDone,
        'custom': customOrder,
        'lines': [for (final l in lines) l.toJson()],
      }),
    );
    _prefs?.setString(
      _kProducts,
      jsonEncode([for (final p in products.values) p.toJson()]),
    );
  }

  void _changed() {
    _save();
    notifyListeners();
  }

  // ------------------------------------------------------------ import

  /// Zwraca (liczba lokacji, liczba produktów).
  (int, int) applyImport(ImportResult r, {required String fileName}) {
    for (final p in r.products) {
      products.putIfAbsent(p.materialId, () => Product(materialId: p.materialId))
          .mergeFrom(p);
    }
    if (r.lines.isNotEmpty) {
      lines = r.lines;
      slipId = _newSlipId();
      activePalletId = '';
      _resetCustom();
      final m = RegExp(r'(\d{5,})').firstMatch(fileName);
      title = m?.group(1) ?? fileName.replaceAll(RegExp(r'\.[^.]+$'), '');
    }
    _changed();
    return (r.lines.length, r.products.length);
  }

  void clearPickSlip() {
    lines = [];
    title = '';
    slipId = '';
    activePalletId = '';
    _resetCustom();
    _changed();
  }

  // ------------------------------------------------------------ edycja

  void toggleLine(PickLine l, bool value) {
    setLinesDone([l], value);
  }

  void setGroupDone(MaterialGroup g, bool value) =>
      setLinesDone(g.lines, value);

  void resetDone() => setLinesDone(lines, false);

  /// Ustawia „Zrobione” i aktualizuje historię: zaznaczenie dopisuje lokację
  /// z bieżącą godziną i kładzie ją na wybraną paletę, odznaczenie to cofa.
  void setLinesDone(Iterable<PickLine> target, bool value) {
    final changed = target.where((l) => l.done != value).toList();
    if (changed.isEmpty) return;
    for (final l in changed) {
      l.done = value;
    }
    if (value) {
      final now = DateTime.now();
      final day = dayKey(now);
      _history.putIfAbsent(day, () => []).addAll([
        for (final l in changed)
          HistoryEntry(
            time: now,
            slipId: slipId,
            lineId: l.id,
            location: l.location,
            materialId: l.materialId,
            quantity: l.quantity,
            uom: l.uom,
          ),
      ]);
      _saveHistoryDay(day);
      _rememberSlipTitle();
      final pallet = activePallet;
      if (pallet != null) {
        pallet.items.addAll(changed.map(PalletItem.fromLine));
        _savePallets();
      }
    } else {
      final ids = {for (final l in changed) l.id};
      for (final day in _history.keys.toList()) {
        final entries = _history[day]!;
        final before = entries.length;
        entries.removeWhere((e) => e.slipId == slipId && ids.contains(e.lineId));
        if (entries.length != before) _saveHistoryDay(day);
      }
      _takeOffPallets(slipId, ids);
      _savePallets();
    }
    _changed();
  }

  /// Zmienia numer pick slipu – bieżącego i/lub zapisanego w historii.
  void renameSlip(String id, String newTitle) {
    final t = newTitle.trim();
    if (t.isEmpty) return;
    if (id == slipId) title = t;
    if (_slipTitles.containsKey(id)) {
      _slipTitles[id] = t;
      _saveSlipTitles();
    }
    _changed();
  }

  void upsertProduct(Product p) {
    products[p.materialId] = p;
    _changed();
  }

  void deleteProduct(String materialId) {
    products.remove(materialId);
    _changed();
  }

  void setSort(SortMode m) {
    sort = m;
    _changed();
  }

  /// Nowy pick slip = pusta zakładka „Własne”.
  void _resetCustom() {
    customOrder = [];
    editing = false;
    if (sort == SortMode.custom) sort = SortMode.bySum;
  }

  void setEditing(bool v) {
    editing = v;
    notifyListeners();
  }

  /// Dodaje produkt na koniec zakładki „Własne” albo go z niej usuwa.
  void toggleCustom(String materialId) {
    if (!customOrder.remove(materialId)) customOrder.add(materialId);
    _changed();
  }

  /// [to] – pozycja po wyjęciu przenoszonego elementu.
  void moveCustom(int from, int to) {
    customOrder.insert(to, customOrder.removeAt(from));
    _changed();
  }

  void setHideDone(bool v) {
    hideDone = v;
    _changed();
  }

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  // ------------------------------------------------------------ historia

  static String dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Dni z wpisami, od najnowszego.
  List<String> get historyDays =>
      _history.keys.toList()..sort((a, b) => b.compareTo(a));

  /// Wpisy z danego dnia w kolejności wykonania.
  List<HistoryEntry> historyOf(String day) => _history[day] ?? const [];

  /// Czy order powstał z kliknięć „+1 pick”.
  static bool isTapOrder(String id) => id.startsWith('Q');

  /// Bieżący order licznika; null, gdy zakończony albo z innego dnia.
  String? get tapOrderId =>
      _tapOrderId.isNotEmpty && _tapOrderDay == dayKey(DateTime.now())
          ? _tapOrderId
          : null;

  /// Liczba picków w bieżącym orderze licznika.
  int get tapCount {
    final id = tapOrderId;
    return id == null
        ? 0
        : historyOf(_tapOrderDay).where((e) => e.slipId == id).length;
  }

  void _setTapOrder(String id, String day) {
    _tapOrderId = id;
    _tapOrderDay = day;
    _prefs?.setString(_kTapOrder, '$day|$id');
  }

  /// Dodaje jeden pick z bieżącą godziną; w razie potrzeby zaczyna order.
  void addTap() {
    final now = DateTime.now();
    final day = dayKey(now);
    final ms = now.microsecondsSinceEpoch.toRadixString(36);
    var id = tapOrderId;
    if (id == null) {
      var last = 0;
      for (final e in historyOf(day)) {
        final m = RegExp(r'^Mały order (\d{1,6})$')
            .firstMatch(slipTitleOrEmpty(e.slipId));
        final n = m == null ? 0 : int.parse(m.group(1)!);
        if (n > last) last = n;
      }
      id = 'Q$ms';
      _slipTitles[id] = 'Mały order ${last + 1}';
      _saveSlipTitles();
      _setTapOrder(id, day);
    }
    _insertHistory([
      HistoryEntry(
        time: now,
        slipId: id,
        lineId: ms,
        location: '',
        materialId: '',
        quantity: 0,
        uom: 'CS',
      ),
    ]);
    notifyListeners();
  }

  /// Cofa ostatnie kliknięcie „+1 pick”.
  void undoTap() {
    final id = tapOrderId;
    final entries = _history[_tapOrderDay];
    if (id == null || entries == null) return;
    final i = entries.lastIndexWhere((e) => e.slipId == id);
    if (i < 0) return;
    entries.removeAt(i);
    _saveHistoryDay(_tapOrderDay);
    notifyListeners();
  }

  /// Zamyka order – następne kliknięcie zacznie nowy.
  void finishTapOrder() {
    _setTapOrder('', '');
    notifyListeners();
  }

  /// Godziny orderu dodanego ręcznie; null dla zwykłego pick slipu.
  ManualOrder? manualOrder(String id) => _manual[id];

  /// Dodaje order ręczny do historii albo zastępuje istniejący [id].
  /// Lokacje rozkłada równo między [from] a [to]. Zwraca funkcję cofającą.
  VoidCallback saveManualOrder({
    String? id,
    required String title,
    required DateTime from,
    required DateTime to,
    required List<ManualPick> picks,
  }) {
    final restore = id == null ? null : _removeFromHistory(id);
    final orderId =
        id ?? 'M${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final span = to.difference(from).inMilliseconds;
    _insertHistory([
      for (var i = 0; i < picks.length; i++)
        HistoryEntry(
          time: from.add(Duration(
              milliseconds: span * (2 * i + 1) ~/ (2 * picks.length))),
          slipId: orderId,
          lineId: 'M$i',
          location: picks[i].location,
          materialId: picks[i].materialId,
          quantity: picks[i].quantity,
          uom: 'CS',
        ),
    ]);
    _manual[orderId] = ManualOrder(from, to);
    _slipTitles[orderId] = title;
    _saveManual();
    _saveSlipTitles();
    notifyListeners();
    return () {
      _removeFromHistory(orderId);
      restore?.call();
      notifyListeners();
    };
  }

  /// Usuwa pick slip z historii danego dnia (order ręczny – w całości).
  /// Zaznaczenia i palety zostają. Zwraca funkcję cofającą.
  VoidCallback deleteFromHistory(String id, String day) {
    final restore =
        _removeFromHistory(id, day: _manual.containsKey(id) ? null : day);
    notifyListeners();
    return () {
      restore();
      notifyListeners();
    };
  }

  /// Usuwa wpisy pick slipu (z [day] albo ze wszystkich dni) i zwraca
  /// funkcję, która je przywraca.
  VoidCallback _removeFromHistory(String id, {String? day}) {
    final removed = <HistoryEntry>[];
    for (final d in day == null ? _history.keys.toList() : [day]) {
      final entries = _history[d];
      if (entries == null) continue;
      final mine = entries.where((e) => e.slipId == id).toList();
      if (mine.isEmpty) continue;
      removed.addAll(mine);
      entries.removeWhere((e) => e.slipId == id);
      _saveHistoryDay(d);
    }
    final manual = _manual.remove(id);
    final oldTitle = _slipTitles[id];
    if (manual != null) {
      _slipTitles.remove(id);
      _saveManual();
      _saveSlipTitles();
    }
    return () {
      _insertHistory(removed);
      if (manual != null) {
        _manual[id] = manual;
        _slipTitles[id] = oldTitle ?? '';
        _saveManual();
        _saveSlipTitles();
      }
    };
  }

  /// Wstawia wpisy do właściwych dni, zachowując kolejność czasową.
  void _insertHistory(List<HistoryEntry> entries) {
    final days = <String>{};
    for (final e in entries) {
      final day = dayKey(e.time);
      _history.putIfAbsent(day, () => []).add(e);
      days.add(day);
    }
    for (final day in days) {
      mergeSort<HistoryEntry>(_history[day]!,
          compare: (a, b) => a.time.compareTo(b.time));
      _saveHistoryDay(day);
    }
  }

  String slipTitleOrEmpty(String id) => _slipTitles[id] ?? '';

  String slipTitle(String id) {
    final t = slipTitleOrEmpty(id);
    return t.isEmpty ? 'bez numeru' : t;
  }

  // ------------------------------------------------------------ palety

  /// Palety bieżącego pick slipu.
  List<Pallet> get pallets => slipId.isEmpty
      ? const []
      : _pallets.where((p) => p.slipId == slipId).toList();

  /// Palety z poprzednich pick slipów, od najnowszych.
  List<Pallet> get olderPallets =>
      _pallets.where((p) => p.slipId != slipId).toList().reversed.toList();

  List<Pallet> palletsOfSlip(String id) =>
      _pallets.where((p) => p.slipId == id).toList();

  Pallet? get activePallet {
    for (final p in pallets) {
      if (p.id == activePalletId) return p;
    }
    return null;
  }

  /// Paleta, na której leży lokacja z bieżącego pick slipu.
  Pallet? palletOfLine(String lineId) {
    for (final p in pallets) {
      if (p.items.any((i) => i.lineId == lineId)) return p;
    }
    return null;
  }

  /// Lokacje zrobione, ale nieprzypisane do żadnej palety.
  List<PalletItem> get itemsWithoutPallet {
    final placed = {
      for (final p in pallets)
        for (final i in p.items) i.lineId,
    };
    return [
      for (final l in lines)
        if (l.done && !placed.contains(l.id)) PalletItem.fromLine(l),
    ];
  }

  /// Sumy wg produktu, od największej ilości.
  List<PalletProduct> palletProducts(List<PalletItem> items) {
    final byMat = <String, List<PalletItem>>{};
    for (final i in items) {
      byMat.putIfAbsent(i.materialId, () => []).add(i);
    }
    return [
      for (final e in byMat.entries) PalletProduct(e.key, products[e.key], e.value),
    ]..sort((a, b) => b.quantity.compareTo(a.quantity));
  }

  /// Tworzy paletę „Paleta N” i od razu ją wybiera.
  void addPallet() {
    if (lines.isEmpty) return;
    var last = 0;
    for (final p in pallets) {
      final m = RegExp(r'^Paleta (\d{1,6})$').firstMatch(p.name);
      final n = m == null ? 0 : int.parse(m.group(1)!);
      if (n > last) last = n;
    }
    final p = Pallet(
      id: 'P${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      slipId: slipId,
      name: 'Paleta ${last + 1}',
    );
    _pallets.add(p);
    activePalletId = p.id;
    _rememberSlipTitle();
    _savePallets();
    _changed();
  }

  void setActivePallet(String id) {
    activePalletId = id;
    _changed();
  }

  void renamePallet(Pallet p, String name) {
    if (name.trim().isEmpty) return;
    p.name = name.trim();
    _savePallets();
    _changed();
  }

  /// Usuwa paletę; jej lokacje pozostają zrobione, ale bez palety.
  void deletePallet(Pallet p) {
    _pallets.remove(p);
    if (activePalletId == p.id) activePalletId = '';
    _savePallets();
    _changed();
  }

  /// Przenosi lokacje na [target]; null = zdejmuje z palety.
  void moveItems(String ofSlip, List<PalletItem> items, Pallet? target) {
    final moved = List.of(items);
    _takeOffPallets(ofSlip, {for (final i in moved) i.lineId});
    target?.items.addAll(moved);
    _savePallets();
    _changed();
  }

  void _takeOffPallets(String ofSlip, Set<String> lineIds) {
    for (final p in _pallets) {
      if (p.slipId == ofSlip) {
        p.items.removeWhere((i) => lineIds.contains(i.lineId));
      }
    }
  }

  // ------------------------------------------------------------ widoki

  /// Grupy wg Material ID – kolor przypisany wg kolejności z pliku.
  List<MaterialGroup> get allGroups {
    final order = <String>[];
    final byMat = <String, List<PickLine>>{};
    for (final l in lines) {
      byMat.putIfAbsent(l.materialId, () {
        order.add(l.materialId);
        return [];
      }).add(l);
    }
    return [
      for (var i = 0; i < order.length; i++)
        MaterialGroup(
          materialId: order[i],
          lines: byMat[order[i]]!,
          product: products[order[i]],
          colorIndex: i,
        ),
    ];
  }

  /// Produkty z zakładki „Własne”, w kolejności użytkownika.
  List<MaterialGroup> get customGroups {
    final byId = {for (final g in allGroups) g.materialId: g};
    return [
      for (final id in customOrder)
        if (byId[id] case final g?) g,
    ];
  }

  List<MaterialGroup> get visibleGroups {
    final q = query.trim().toUpperCase();
    final source = sort == SortMode.custom ? customGroups : allGroups;
    final groups = source.where((g) {
      if (hideDone && g.allDone) return false;
      if (q.isEmpty) return true;
      return g.materialId.toUpperCase().contains(q) ||
          (g.product?.nazwa.toUpperCase().contains(q) ?? false) ||
          g.lines.any((l) => l.location.toUpperCase().contains(q));
    }).toList();

    int bySum(MaterialGroup a, MaterialGroup b) => b.total.compareTo(a.total);
    switch (sort) {
      case SortMode.bySum:
        groups.sort(bySum);
      case SortMode.bySize:
        groups.sort((a, b) {
          final c = sizeRank(a.sizeClass).compareTo(sizeRank(b.sizeClass));
          return c != 0 ? c : bySum(a, b);
        });
      case SortMode.byLocation:
        for (final g in groups) {
          g.lines.sort((a, b) => a.location.compareTo(b.location));
        }
        groups.sort((a, b) => a.lines.first.location.compareTo(b.lines.first.location));
      case SortMode.custom:
        break; // kolejność już ustawiona przez użytkownika
    }
    // Zakończone grupy na koniec listy.
    final open = groups.where((g) => !g.allDone).toList();
    final closed = groups.where((g) => g.allDone).toList();
    return [...open, ...closed];
  }

  Progress get locationsProgress =>
      Progress(lines.where((l) => l.done).length, lines.length);

  Progress get quantityProgress => Progress(
        lines.where((l) => l.done).fold(0, (s, l) => s + l.quantity),
        lines.fold(0, (s, l) => s + l.quantity),
      );

  Progress get materialsProgress {
    final g = allGroups;
    return Progress(g.where((x) => x.allDone).length, g.length);
  }

  int get missingProductData =>
      allGroups.where((g) => g.product == null || g.product!.isEmpty).length;

  // ------------------------------------------------------------ eksport

  String exportPickSlipCsv() {
    final rows = <List<String>>[
      ['Location ID', 'Quantity', 'UOM', 'Zrobione', 'Klasa', 'Wymiary', 'Waga', 'Material ID'],
    ];
    // „Własne” to tylko część produktów – eksport ma objąć cały pick slip.
    for (final g in sort == SortMode.custom ? allGroups : visibleGroups) {
      final p = g.product;
      for (final l in g.lines) {
        rows.add([
          l.location, '${l.quantity}', l.uom, l.done ? 'TAK' : '',
          p?.klasa ?? '', p?.wymiary ?? '', p?.waga ?? '', l.materialId,
        ]);
      }
      rows.add(['SUMA', '${g.total}', '', g.allDone ? 'TAK' : '',
        p?.klasa ?? '', p?.wymiary ?? '', p?.waga ?? '', g.materialId]);
    }
    rows.add(['RAZEM (Total PickSlip Quantity)', '${quantityProgress.total}']);
    return toCsv(rows);
  }

  String exportProductsCsv() {
    final list = products.values.toList()
      ..sort((a, b) => a.materialId.compareTo(b.materialId));
    return toCsv([
      ['Material ID', 'Klasa', 'Wymiary', 'Waga', 'Nazwa'],
      for (final p in list) [p.materialId, p.klasa, p.wymiary, p.waga, p.nazwa],
    ]);
  }
}
