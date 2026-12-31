/// Modele danych: linia pick slipu, produkt (baza wymiarów) i grupa materiału.
library;

class PickLine {
  PickLine({
    required this.id,
    required this.location,
    required this.quantity,
    required this.uom,
    required this.materialId,
    this.done = false,
  });

  final String id;
  final String location;
  final int quantity;
  final String uom;
  final String materialId;
  bool done;

  Map<String, dynamic> toJson() => {
        'id': id,
        'location': location,
        'quantity': quantity,
        'uom': uom,
        'materialId': materialId,
        'done': done,
      };

  factory PickLine.fromJson(Map<String, dynamic> j) => PickLine(
        id: j['id'] as String,
        location: j['location'] as String? ?? '',
        quantity: (j['quantity'] as num?)?.toInt() ?? 0,
        uom: j['uom'] as String? ?? '',
        materialId: j['materialId'] as String? ?? '',
        done: j['done'] as bool? ?? false,
      );
}

/// Klasa wielkości kartonu: B (duży), M (średni), S (mały).
enum SizeClass { b, m, s, unknown }

SizeClass sizeClassOf(String raw) {
  switch (raw.trim().toUpperCase()) {
    case 'B':
      return SizeClass.b;
    case 'M':
      return SizeClass.m;
    case 'S':
      return SizeClass.s;
    default:
      return SizeClass.unknown;
  }
}

/// Kolejność sortowania „wg wielkości”: B → M → S → brak.
int sizeRank(SizeClass c) => switch (c) {
      SizeClass.b => 0,
      SizeClass.m => 1,
      SizeClass.s => 2,
      SizeClass.unknown => 3,
    };

class Product {
  Product({
    required this.materialId,
    this.klasa = '',
    this.wymiary = '',
    this.waga = '',
    this.nazwa = '',
  });

  final String materialId;
  String klasa;
  String wymiary;
  String waga;
  String nazwa;

  SizeClass get sizeClass => sizeClassOf(klasa);

  /// Waga jednego kartonu w kg; null, gdy nieznana.
  double? get wagaKg => parseWeightKg(waga);

  bool get isEmpty =>
      klasa.isEmpty && wymiary.isEmpty && waga.isEmpty && nazwa.isEmpty;

  /// Uzupełnia puste pola danymi z [other] (lub nadpisuje, gdy [overwrite]).
  void mergeFrom(Product other, {bool overwrite = true}) {
    String pick(String mine, String theirs) {
      if (theirs.isEmpty) return mine;
      if (mine.isEmpty || overwrite) return theirs;
      return mine;
    }

    klasa = pick(klasa, other.klasa);
    wymiary = pick(wymiary, other.wymiary);
    waga = pick(waga, other.waga);
    nazwa = pick(nazwa, other.nazwa);
  }

  Map<String, dynamic> toJson() => {
        'materialId': materialId,
        'klasa': klasa,
        'wymiary': wymiary,
        'waga': waga,
        'nazwa': nazwa,
      };

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        materialId: j['materialId'] as String,
        klasa: j['klasa'] as String? ?? '',
        wymiary: j['wymiary'] as String? ?? '',
        waga: j['waga'] as String? ?? '',
        nazwa: j['nazwa'] as String? ?? '',
      );
}

/// Grupa lokacji z tym samym Material ID (odpowiednik bloku z wierszem SUMA).
class MaterialGroup {
  MaterialGroup({
    required this.materialId,
    required this.lines,
    required this.product,
    required this.colorIndex,
  });

  final String materialId;
  final List<PickLine> lines;
  final Product? product;
  final int colorIndex;

  int get total => lines.fold(0, (s, l) => s + l.quantity);
  int get remaining =>
      lines.where((l) => !l.done).fold(0, (s, l) => s + l.quantity);
  int get doneLines => lines.where((l) => l.done).length;
  bool get allDone => lines.every((l) => l.done);
  bool get noneDone => lines.every((l) => !l.done);
  SizeClass get sizeClass => product?.sizeClass ?? SizeClass.unknown;
}

/// Wpis historii: jedna lokacja oznaczona jako zrobiona.
class HistoryEntry {
  const HistoryEntry({
    required this.time,
    required this.slipId,
    required this.lineId,
    required this.location,
    required this.materialId,
    required this.quantity,
    required this.uom,
  });

  final DateTime time;

  /// Wewnętrzny identyfikator pick slipu – nie zmienia się przy edycji numeru.
  final String slipId;
  final String lineId;
  final String location;
  final String materialId;
  final int quantity;
  final String uom;

  /// Zwarty zapis (jedna linia, pola rozdzielone tabulatorem).
  String encode() => [
        '${time.millisecondsSinceEpoch}', slipId, lineId, '$quantity',
        uom, materialId, location,
      ].map((v) => v.replaceAll(RegExp(r'[\t\r\n]'), ' ')).join('\t');

  /// Zwraca null dla uszkodzonego wpisu.
  static HistoryEntry? decode(String s) {
    final f = s.split('\t');
    if (f.length < 7) return null;
    final ms = int.tryParse(f[0]);
    if (ms == null) return null;
    return HistoryEntry(
      time: DateTime.fromMillisecondsSinceEpoch(ms),
      slipId: f[1],
      lineId: f[2],
      quantity: int.tryParse(f[3]) ?? 0,
      uom: f[4],
      materialId: f[5],
      location: f[6],
    );
  }
}

/// Godziny orderu dodanego ręcznie do historii.
class ManualOrder {
  const ManualOrder(this.from, this.to);
  final DateTime from;
  final DateTime to;

  Map<String, dynamic> toJson() =>
      {'f': from.millisecondsSinceEpoch, 't': to.millisecondsSinceEpoch};

  factory ManualOrder.fromJson(Map<String, dynamic> j) => ManualOrder(
        DateTime.fromMillisecondsSinceEpoch(j['f'] as int),
        DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
      );
}

/// Lokacja orderu ręcznego; [location] puste = bez szczegółów.
typedef ManualPick = ({String location, String materialId, int quantity});

/// „7,82 kg”, „380 g”, „2.15 lbs” → kilogramy (bez jednostki = kg).
double? parseWeightKg(String raw) {
  final m = RegExp(r'(\d+(?:[.,]\d+)?)\s*([a-z]*)').firstMatch(raw.toLowerCase());
  if (m == null) return null;
  final v = double.tryParse(m.group(1)!.replaceAll(',', '.'));
  if (v == null || v <= 0) return null;
  return switch (m.group(2)) {
    '' || 'kg' => v,
    'g' => v / 1000,
    'lb' || 'lbs' => v * 0.45359237,
    _ => null,
  };
}

/// Liczba kartonów w pozycji: CS = ilość, PLT-16CS = ilość × 16.
/// Null dla innych jednostek – wtedy wagi nie da się policzyć.
int? cartonsOf(int quantity, String uom) {
  final u = uom.trim().toUpperCase();
  if (u.isEmpty || u == 'CS') return quantity;
  final m = RegExp(r'^PLT-(\d+)CS').firstMatch(u);
  return m == null ? null : quantity * int.parse(m.group(1)!);
}

/// Spikowana lokacja odłożona na paletę.
class PalletItem {
  const PalletItem({
    required this.lineId,
    required this.location,
    required this.materialId,
    required this.quantity,
    required this.uom,
  });

  PalletItem.fromLine(PickLine l)
      : this(
          lineId: l.id,
          location: l.location,
          materialId: l.materialId,
          quantity: l.quantity,
          uom: l.uom,
        );

  final String lineId;
  final String location;
  final String materialId;
  final int quantity;
  final String uom;

  Map<String, dynamic> toJson() =>
      {'l': lineId, 'loc': location, 'm': materialId, 'q': quantity, 'u': uom};

  factory PalletItem.fromJson(Map<String, dynamic> j) => PalletItem(
        lineId: j['l'] as String,
        location: j['loc'] as String? ?? '',
        materialId: j['m'] as String? ?? '',
        quantity: (j['q'] as num?)?.toInt() ?? 0,
        uom: j['u'] as String? ?? '',
      );
}

class Pallet {
  Pallet({
    required this.id,
    required this.slipId,
    required this.name,
    List<PalletItem>? items,
  }) : items = items ?? [];

  final String id;

  /// Pick slip, do którego należy paleta.
  final String slipId;
  String name;
  final List<PalletItem> items;

  Map<String, dynamic> toJson() => {
        'id': id,
        'slip': slipId,
        'name': name,
        'items': [for (final i in items) i.toJson()],
      };

  factory Pallet.fromJson(Map<String, dynamic> j) => Pallet(
        id: j['id'] as String,
        slipId: j['slip'] as String? ?? '',
        name: j['name'] as String? ?? 'Paleta',
        items: [
          for (final i in (j['items'] as List? ?? []))
            PalletItem.fromJson(i as Map<String, dynamic>),
        ],
      );
}

/// Suma jednego produktu na palecie.
class PalletProduct {
  PalletProduct(this.materialId, this.product, this.items);
  final String materialId;
  final Product? product;
  final List<PalletItem> items;

  int get quantity => items.fold(0, (s, i) => s + i.quantity);

  /// Łączna waga w kg; null, gdy nie da się jej policzyć.
  double? get weight {
    final unit = product?.wagaKg;
    if (unit == null) return null;
    var cartons = 0;
    for (final i in items) {
      final c = cartonsOf(i.quantity, i.uom);
      if (c == null) return null;
      cartons += c;
    }
    return cartons * unit;
  }
}

// Zapisywany jest indeks – nowe tryby dopisuj na końcu.
enum SortMode { bySum, bySize, byLocation, custom }

class ImportResult {
  ImportResult({required this.lines, required this.products});
  final List<PickLine> lines;
  final List<Product> products;
}
