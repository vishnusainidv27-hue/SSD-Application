import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  PackingLine cow(double l, [String n = 'x']) =>
      PackingLine(customerName: n, milkType: MilkType.cow, litres: l);
  PackingLine buf(double l, [String n = 'x']) =>
      PackingLine(customerName: n, milkType: MilkType.buffalo, litres: l);
  PackingLine bucket(MilkType t, double l, String n) =>
      PackingLine(customerName: n, milkType: t, litres: l, bucket: true);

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
    expect(p.bucketCount, 0);
    expect(p.totalLitres, 5);
  });

  test('a big bottle customer gets only 1 L and 0.5 L bottles (no 6 L rule)',
      () {
    final p = BottlePacking.from([buf(7.5, 'Big Co')]);
    final b = p.byMilk[MilkType.buffalo]!;
    expect(b.oneLitre, 7);
    expect(b.halfLitre, 1);
    expect(p.bucketCount, 0);
  });

  test(
      "the user's example: 2 L bottle customer, 2 L and 5 L bucket customers "
      '→ 1 L bottle 2, 2 L bucket 1, 5 L bucket 1', () {
    final p = BottlePacking.from([
      cow(2, 'Bottle customer'),
      bucket(MilkType.cow, 2, 'Two litre bucket'),
      bucket(MilkType.cow, 5, 'Five litre bucket'),
    ]);
    final c = p.byMilk[MilkType.cow]!;
    expect(c.oneLitre, 2);
    expect(c.halfLitre, 0);
    expect(c.buckets, {2.0: 1, 5.0: 1});
    expect(c.bucketSizes, [2.0, 5.0]);
    expect(p.smallBottles, 2);
    expect(p.bucketCount, 2);
    expect(p.totalLitres, 9);
  });

  test('buckets are exact size, per milk; same sizes are counted together', () {
    final p = BottlePacking.from([
      bucket(MilkType.buffalo, 9, 'Sagar Patel'),
      bucket(MilkType.buffalo, 2.5, 'A'),
      bucket(MilkType.buffalo, 2.5, 'B'),
      bucket(MilkType.cow, 2.5, 'C'),
    ]);
    expect(p.byMilk[MilkType.buffalo]!.buckets, {9.0: 1, 2.5: 2});
    expect(p.byMilk[MilkType.cow]!.buckets, {2.5: 1});
    expect(p.bucketCount, 4);
    expect(p.smallBottles, 0);
    expect(p.bucketLines.map((b) => b.customerName),
        ['A', 'B', 'C', 'Sagar Patel']);
    expect(BottlePacking.bucketLabel(9, MilkType.buffalo), '9 L Bucket (B)');
    expect(BottlePacking.bucketLabel(2.5, MilkType.cow), '2.5 L Bucket (C)');
  });

  test('odd amounts round up to a 0.5 L bottle; 0 L is ignored', () {
    final p = BottlePacking.from(
        [cow(0.25), cow(1.75), cow(0), bucket(MilkType.cow, 0, 'Z')]);
    final c = p.byMilk[MilkType.cow]!;
    expect(c.oneLitre, 1);
    expect(c.halfLitre, 3);
    expect(p.bucketCount, 0);
  });

  test('text sheet matches the shop format, with buckets', () {
    final text = BottlePacking.from([
      for (var i = 0; i < 4; i++) cow(1.5),
      cow(2),
      bucket(MilkType.buffalo, 9, 'Sagar Patel'),
      for (var i = 0; i < 9; i++) buf(2.5),
    ]).toText(heading: 'Total for tomorrow morning');
    expect(text, contains('TOTAL FOR TOMORROW MORNING'));
    expect(text, contains('C (Cow Milk)     - 8'));
    expect(text, contains('B (Buffalo Milk) - 22.5'));
    expect(text, contains('B (Sagar Patel)  - 9'));
    expect(text, contains('TOTAL MILK       - 39.5'));
    expect(text, contains('9 L Bucket (B) - 1'));
    expect(text, contains('1 L Bottles    - 24'));
    expect(text, contains('0.5 L Bottles  - 13'));
    expect(text, contains('TOTAL Bottles  - 37'));
    expect(text, contains('TOTAL BUCKETS  - 1'));
    expect(text, isNot(contains('6 L')));
  });

  test('no buckets: no bucket lines in the text', () {
    final text =
        BottlePacking.from([cow(1)]).toText(heading: 'Total for today morning');
    expect(text, isNot(contains('BUCKET')));
  });

  test('customer packing reads as bottle when missing, and round-trips', () {
    expect(PackingType.fromName(null), PackingType.bottle);
    expect(PackingType.fromName('bucket'), PackingType.bucket);
    expect(PackingType.fromName('anything'), PackingType.bottle);
    final c = CustomerModel(
      id: 'c1',
      name: 'Sagar Patel',
      mobile: '9999999999',
      societyName: 'S',
      blockName: 'A',
      floor: '1',
      flatNumber: '101',
      landmark: '',
      finalAddress: 'Flat 101',
      packing: PackingType.bucket,
    );
    expect(c.toMap()['packing'], 'bucket');
    expect(c.copyWith(name: 'X').packing, PackingType.bucket);
    expect(c.withDeliveryBoy('b1').packing, PackingType.bucket);
    expect(
        CustomerModel(
          id: 'c2',
          name: 'n',
          mobile: 'm',
          societyName: 's',
          blockName: 'b',
          floor: 'f',
          flatNumber: '1',
          landmark: '',
          finalAddress: 'a',
        ).packing,
        PackingType.bottle);
  });
}
