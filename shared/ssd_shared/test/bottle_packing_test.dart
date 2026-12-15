import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  PackingLine cow(double l, [String n = 'x']) =>
      PackingLine(customerName: n, milkType: MilkType.cow, litres: l);
  PackingLine buf(double l, [String n = 'x']) =>
      PackingLine(customerName: n, milkType: MilkType.buffalo, litres: l);

  test('splits litres into 1 L and 0.5 L bottles per milk', () {
    final p = BottlePacking.from([cow(2), cow(1.5), cow(0.5), buf(1)]);
    final c = p.byMilk[MilkType.cow]!;
    expect(c.oneLitre, 3);
    expect(c.halfLitre, 2);
    expect(c.litres, 4);
    expect(p.byMilk[MilkType.buffalo]!.oneLitre, 1);
    expect(p.oneLitreBottles, 4);
    expect(p.halfLitreBottles, 2);
    expect(p.smallBottles, 6);
    expect(p.totalLitres, 5);
  });

  test('6 L or more goes in 6 L bottles, listed by customer', () {
    final p =
        BottlePacking.from([buf(6, 'Sagar Patel'), buf(7.5, 'Big Co'), buf(1)]);
    expect(p.bigBottleCount, 2);
    expect(p.bigBottles.map((b) => b.customerName), ['Big Co', 'Sagar Patel']);
    final b = p.byMilk[MilkType.buffalo]!;
    expect(b.oneLitre, 2); // 1 (leftover of 7.5) + 1
    expect(b.halfLitre, 1);
    expect(p.totalLitres, 14.5);
  });

  test('odd amounts round up to a 0.5 L bottle; 0 L is ignored', () {
    final p = BottlePacking.from([cow(0.25), cow(1.75), cow(0)]);
    final c = p.byMilk[MilkType.cow]!;
    expect(c.oneLitre, 1);
    expect(c.halfLitre, 3);
  });

  test('text sheet matches the shop format', () {
    final text = BottlePacking.from([
      for (var i = 0; i < 4; i++) cow(1.5),
      cow(2),
      buf(6, 'Sagar Patel'),
      for (var i = 0; i < 9; i++) buf(2.5),
    ]).toText(heading: 'Total for tomorrow');
    expect(text, contains('TOTAL FOR TOMORROW'));
    expect(text, contains('C (Cow Milk)     - 8'));
    expect(text, contains('B (Buffalo Milk) - 22.5'));
    expect(text, contains('B (Sagar Patel)  - 6'));
    expect(text, contains('TOTAL MILK       - 36.5'));
    expect(text, contains('1 L Bottles    - 24'));
    expect(text, contains('0.5 L Bottles  - 13'));
    expect(text, contains('TOTAL Bottles  - 37'));
    expect(text, contains('6 L BOTTLES  - 1'));
  });
}
