import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  DeliveryModel row(DeliveryStatus status,
          {DeliverySlot slot = DeliverySlot.morning}) =>
      DeliveryModel(
        customerId: 'c1',
        date: DateTime(2026, 9, 20),
        milkType: MilkType.cow,
        quantityLitres: 1,
        rateApplied: 60,
        status: status,
        deliveryBoyId: 'boy1',
        timeSlot: slot,
      );

  test('an admin can set a past row back to pending, with no mark time', () async {
    final db = FakeFirebaseFirestore();
    final service = FirestoreService(firestore: db);

    await service.saveDelivery(row(DeliveryStatus.pending));

    final doc = await db.collection('deliveries')
        .doc('c1_20260920_cow').get();
    expect(doc.data()!['status'], 'pending');
    expect(doc.data()!.containsKey('markedAt'), isFalse);
  });

  test('a real mark is stamped, and lands on the row for its slot', () async {
    final db = FakeFirebaseFirestore();
    final service = FirestoreService(firestore: db);

    await service.saveDelivery(row(DeliveryStatus.delivered,
        slot: DeliverySlot.evening));

    final evening = await db.collection('deliveries')
        .doc('c1_20260920_cow_evening').get();
    final morning = await db.collection('deliveries')
        .doc('c1_20260920_cow').get();
    expect(evening.data()!['status'], 'delivered');
    expect(evening.data()!.containsKey('markedAt'), isTrue);
    expect(morning.exists, isFalse);
  });
}
