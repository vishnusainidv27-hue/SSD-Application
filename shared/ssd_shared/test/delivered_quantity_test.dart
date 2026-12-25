import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// [DeliveryModel.markedByDeliveryBoy]: a different quantity at the door.
void main() {
  final row = DeliveryModel(
    customerId: 'c1',
    date: DateTime(2026, 9, 25),
    milkType: MilkType.buffalo,
    quantityLitres: 2,
    rateApplied: 85,
    status: DeliveryStatus.pending,
    deliveryBoyId: 'boy1',
    timeSlot: DeliverySlot.evening,
  );
  DeliveryModel mark(DeliveryModel d, DeliveryStatus s, [double? litres]) =>
      d.markedByDeliveryBoy(s, deliveryBoyId: 'boy1', givenLitres: litres);

  test('the amount uses what was given, on the same row', () {
    final d = mark(row, DeliveryStatus.delivered, 1);
    expect(d.id, row.id);
    expect(d.amount, 85);
    expect(d.originalLitres, 2);
    expect(d.remark, 'Quantity changed at delivery: 2 L → 1 L');
  });

  test('changing it again still compares with the original plan', () {
    final d = mark(mark(row, DeliveryStatus.delivered, 1),
        DeliveryStatus.delivered, 2.5);
    expect(d.plannedLitres, 2);
    expect(d.remark, 'Quantity changed at delivery: 2 L → 2.5 L');
  });

  test('entering the planned quantity is a plain delivery', () {
    final d = mark(mark(row, DeliveryStatus.delivered, 1),
        DeliveryStatus.delivered, 2);
    expect(d.plannedLitres, isNull);
    expect(d.remark, isNull);
  });

  test('not delivered goes back to the plan', () {
    final d = mark(
        mark(row, DeliveryStatus.delivered, 1), DeliveryStatus.notDelivered);
    expect(d.quantityLitres, 2);
    expect(d.plannedLitres, isNull);
  });

  test('the bill counts what was given', () async {
    final db = FakeFirebaseFirestore();
    final firestore = FirestoreService(firestore: db);
    await firestore.markDelivery(mark(row, DeliveryStatus.delivered, 1));
    final saved = (await firestore.watchDeliveries('c1').first).single;
    expect(saved.plannedLitres, 2);
    expect(saved.amount, 85);
  });

  test('getDeliveries: one customer, oldest first, without removed rows',
      () async {
    final db = FakeFirebaseFirestore();
    final firestore = FirestoreService(firestore: db);
    Future<void> put(String id, String customer, int day,
            {bool removed = false}) =>
        db.collection('deliveries').doc(id).set(DeliveryModel(
              customerId: customer,
              date: DateTime.utc(2026, 9, day),
              milkType: MilkType.cow,
              quantityLitres: 1,
              rateApplied: 60,
              status: DeliveryStatus.pending,
              removed: removed,
            ).toMap());
    await put('b', 'c1', 12);
    await put('a', 'c1', 11);
    await put('r', 'c1', 10, removed: true);
    await put('x', 'c2', 11);
    final rows = await firestore.getDeliveries('c1');
    expect([for (final r in rows) r.date.day], [11, 12]);
  });
}
