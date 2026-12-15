import '../models/subscription_model.dart';

/// One customer's milk for the day, as the packing sheet sees it.
class PackingLine {
  const PackingLine({
    required this.customerName,
    required this.milkType,
    required this.litres,
  });

  final String customerName;
  final MilkType milkType;
  final double litres;
}

/// A big order packed in 6 L bottles, listed by customer on the sheet.
class BigBottleLine {
  const BigBottleLine(this.customerName, this.milkType, this.bottles);

  final String customerName;
  final MilkType milkType;
  final int bottles;

  double get litres => bottles * BottlePacking.bigBottleLitres;
}

/// Small-bottle count for one milk.
class MilkPacking {
  int oneLitre = 0;
  int halfLitre = 0;

  /// Litres packed in 1 L and 0.5 L bottles (big bottles not included).
  double get litres => oneLitre + halfLitre * 0.5;
  int get bottles => oneLitre + halfLitre;
}

/// The day's packing sheet: how much milk, and how many bottles of each size
/// to fill (the Delivery Boy App's "Bottle packing" page).
///
/// Rules:
/// - An order of [bigBottleLitres] or more goes in 6 L bottles, as many as
///   fit, and is listed by customer; what's left over goes in small bottles.
/// - Small bottles: whole litres in 1 L bottles, the rest in 0.5 L bottles
///   (rounded up, so 0.25 L still gets a 0.5 L bottle).
class BottlePacking {
  BottlePacking._();

  static const double bigBottleLitres = 6;

  final Map<MilkType, MilkPacking> byMilk = {
    for (final t in MilkType.values) t: MilkPacking(),
  };
  final List<BigBottleLine> bigBottles = [];

  factory BottlePacking.from(Iterable<PackingLine> lines) {
    final p = BottlePacking._();
    for (final line in lines) {
      var q = line.litres;
      if (q <= 0) continue;
      final big = (q / bigBottleLitres + 1e-9).floor();
      if (big > 0) {
        p.bigBottles.add(BigBottleLine(line.customerName, line.milkType, big));
        q -= big * bigBottleLitres;
      }
      final m = p.byMilk[line.milkType]!;
      final ones = (q + 1e-9).floor();
      m.oneLitre += ones;
      final rest = q - ones;
      if (rest > 1e-9) m.halfLitre += (rest / 0.5 - 1e-9).ceil();
    }
    p.bigBottles.sort((a, b) => a.customerName.compareTo(b.customerName));
    return p;
  }

  int get oneLitreBottles =>
      byMilk.values.fold(0, (sum, m) => sum + m.oneLitre);
  int get halfLitreBottles =>
      byMilk.values.fold(0, (sum, m) => sum + m.halfLitre);
  int get smallBottles => oneLitreBottles + halfLitreBottles;
  int get bigBottleCount => bigBottles.fold(0, (sum, b) => sum + b.bottles);

  double get totalLitres =>
      byMilk.values.fold<double>(0, (sum, m) => sum + m.litres) +
      bigBottles.fold<double>(0, (sum, b) => sum + b.litres);

  bool get isEmpty => totalLitres == 0;

  /// The sheet as plain text, ready to paste into WhatsApp.
  String toText({required String heading}) {
    String l(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
    String code(MilkType t) => t == MilkType.cow ? 'C' : 'B';
    String name(MilkType t) => t == MilkType.cow ? 'Cow' : 'Buffalo';
    const line = '--------------------------------';
    final b = StringBuffer()..writeln(heading.toUpperCase());
    for (final t in MilkType.values) {
      final m = byMilk[t]!;
      if (m.bottles == 0) continue;
      b.writeln(
          '${code(t)} (${name(t)} Milk)'.padRight(17) + '- ${l(m.litres)}');
    }
    for (final big in bigBottles) {
      b.writeln('${code(big.milkType)} (${big.customerName})'.padRight(17) +
          '- ${l(big.litres)}');
    }
    b
      ..writeln('TOTAL MILK'.padRight(17) + '- ${l(totalLitres)}')
      ..writeln(line)
      ..writeln('BOTTLE PACKING');
    for (final t in MilkType.values) {
      final m = byMilk[t]!;
      if (m.bottles == 0) continue;
      b
        ..writeln()
        ..writeln('${name(t).toUpperCase()} MILK (${code(t)})')
        ..writeln()
        ..writeln('1 L Bottle    - ${m.oneLitre}')
        ..writeln('0.5 L Bottle  - ${m.halfLitre}');
    }
    b
      ..writeln(line)
      ..writeln('TOTAL BOTTLES')
      ..writeln()
      ..writeln('1 L Bottles    - $oneLitreBottles')
      ..writeln('0.5 L Bottles  - $halfLitreBottles')
      ..writeln()
      ..writeln('TOTAL Bottles  - $smallBottles');
    if (bigBottleCount > 0) {
      b
        ..writeln(line)
        ..writeln('6 L BOTTLES  - $bigBottleCount');
    }
    return b.toString().trimRight();
  }
}
