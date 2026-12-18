import '../models/subscription_model.dart';

/// One customer's milk for the day, as the packing sheet sees it.
class PackingLine {
  const PackingLine({
    required this.customerName,
    required this.milkType,
    required this.litres,
    this.bucket = false,
  });

  final String customerName;
  final MilkType milkType;
  final double litres;

  /// A bucket customer ([CustomerModel.packing]): the whole quantity goes in
  /// one bucket of exactly that size instead of bottles.
  final bool bucket;
}

/// One bucket customer's milk, listed by name in the litres part of the sheet.
class BucketLine {
  const BucketLine(this.customerName, this.milkType, this.litres);

  final String customerName;
  final MilkType milkType;
  final double litres;
}

/// Bottle and bucket count for one milk.
class MilkPacking {
  int oneLitre = 0;
  int halfLitre = 0;

  /// Bucket size in litres → how many buckets of that size.
  final Map<double, int> buckets = {};

  /// Litres packed in 1 L and 0.5 L bottles (buckets not included).
  double get litres => oneLitre + halfLitre * 0.5;
  int get bottles => oneLitre + halfLitre;
  int get bucketCount => buckets.values.fold(0, (sum, n) => sum + n);

  /// Bucket sizes, smallest first.
  List<double> get bucketSizes => buckets.keys.toList()..sort();
}

/// The day's packing sheet: how much milk, how many bottles of each size, and
/// which buckets to fill (the Delivery Boy App's "Bottle packing" page).
///
/// Rules:
/// - A bottle customer's milk: whole litres in 1 L bottles, the rest in
///   0.5 L bottles (rounded up, so 0.25 L still gets a 0.5 L bottle).
/// - A bucket customer's milk goes in one bucket of exactly that size, per
///   milk (no fixed bucket sizes), and is not counted in the bottles.
class BottlePacking {
  BottlePacking._();

  final Map<MilkType, MilkPacking> byMilk = {
    for (final t in MilkType.values) t: MilkPacking(),
  };

  /// Bucket customers, by name, for the litres part of the sheet.
  final List<BucketLine> bucketLines = [];

  factory BottlePacking.from(Iterable<PackingLine> lines) {
    final p = BottlePacking._();
    for (final line in lines) {
      final q = line.litres;
      if (q <= 0) continue;
      final m = p.byMilk[line.milkType]!;
      if (line.bucket) {
        p.bucketLines.add(BucketLine(line.customerName, line.milkType, q));
        m.buckets[q] = (m.buckets[q] ?? 0) + 1;
        continue;
      }
      final ones = (q + 1e-9).floor();
      m.oneLitre += ones;
      final rest = q - ones;
      if (rest > 1e-9) m.halfLitre += (rest / 0.5 - 1e-9).ceil();
    }
    p.bucketLines.sort((a, b) => a.customerName.compareTo(b.customerName));
    return p;
  }

  int get oneLitreBottles =>
      byMilk.values.fold(0, (sum, m) => sum + m.oneLitre);
  int get halfLitreBottles =>
      byMilk.values.fold(0, (sum, m) => sum + m.halfLitre);
  int get smallBottles => oneLitreBottles + halfLitreBottles;
  int get bucketCount => byMilk.values.fold(0, (sum, m) => sum + m.bucketCount);

  double get totalLitres =>
      byMilk.values.fold<double>(0, (sum, m) => sum + m.litres) +
      bucketLines.fold<double>(0, (sum, b) => sum + b.litres);

  bool get isEmpty => totalLitres == 0;

  static String litresText(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
  static String code(MilkType t) => t == MilkType.cow ? 'C' : 'B';
  static String milkName(MilkType t) => t == MilkType.cow ? 'Cow' : 'Buffalo';

  /// "9 L Bucket (B)".
  static String bucketLabel(double litres, MilkType t) =>
      '${litresText(litres)} L Bucket (${code(t)})';

  /// The sheet as plain text, ready to paste into WhatsApp.
  String toText({required String heading}) {
    const l = litresText;
    const line = '--------------------------------';
    final b = StringBuffer()..writeln(heading.toUpperCase());
    for (final t in MilkType.values) {
      final m = byMilk[t]!;
      if (m.bottles == 0) continue;
      b.writeln(
          '${code(t)} (${milkName(t)} Milk)'.padRight(17) + '- ${l(m.litres)}');
    }
    for (final bucket in bucketLines) {
      b.writeln(
          '${code(bucket.milkType)} (${bucket.customerName})'.padRight(17) +
              '- ${l(bucket.litres)}');
    }
    b
      ..writeln('TOTAL MILK'.padRight(17) + '- ${l(totalLitres)}')
      ..writeln(line)
      ..writeln('BOTTLE PACKING');
    for (final t in MilkType.values) {
      final m = byMilk[t]!;
      if (m.bottles == 0 && m.bucketCount == 0) continue;
      b
        ..writeln()
        ..writeln('${milkName(t).toUpperCase()} MILK (${code(t)})')
        ..writeln();
      if (m.bottles > 0) {
        b
          ..writeln('1 L Bottle    - ${m.oneLitre}')
          ..writeln('0.5 L Bottle  - ${m.halfLitre}');
      }
      for (final size in m.bucketSizes) {
        b.writeln('${bucketLabel(size, t).padRight(13)} - ${m.buckets[size]}');
      }
    }
    b
      ..writeln(line)
      ..writeln('TOTAL BOTTLES')
      ..writeln()
      ..writeln('1 L Bottles    - $oneLitreBottles')
      ..writeln('0.5 L Bottles  - $halfLitreBottles')
      ..writeln()
      ..writeln('TOTAL Bottles  - $smallBottles');
    if (bucketCount > 0) {
      b
        ..writeln(line)
        ..writeln('TOTAL BUCKETS  - $bucketCount');
    }
    return b.toString().trimRight();
  }
}
