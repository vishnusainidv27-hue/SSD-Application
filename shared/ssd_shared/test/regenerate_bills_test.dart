import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  test('regenerating bills re-prices totals, cascades previousDue, and keeps '
      'any payment already recorded', () async {
    final db = FakeFirebaseFirestore();
    final pricing = PricingService(firestore: db);

    // Two delivered days, each saved at 0 — as a zero-rate delivery would be
    // before repriceZeroRateDeliveries fixes it.
    await db.collection('deliveries').doc('c1_20260901_cow').set({
      'customerId': 'c1',
      'date': DateTime.utc(2026, 9, 1),
      'milkType': 'cow',
      'quantityLitres': 1.0,
      'rateApplied': 60.0, // already fixed by the repair step
      'status': 'delivered',
    });
    await db.collection('deliveries').doc('c1_20261001_cow').set({
      'customerId': 'c1',
      'date': DateTime.utc(2026, 10, 1),
      'milkType': 'cow',
      'quantityLitres': 1.0,
      'rateApplied': 60.0,
      'status': 'delivered',
    });

    // Both bills exist already, generated back when the rate was 0, so their
    // stored totals are stale (this is what the Reports screens would show).
    final septId = PricingService.billIdFor(
        'c1', DateTime(2026, 9, 1), DateTime(2026, 9, 30));
    final octId = PricingService.billIdFor(
        'c1', DateTime(2026, 10, 1), DateTime(2026, 10, 31));
    await db.collection('bills').doc(septId).set({
      'customerId': 'c1',
      'periodFrom': DateTime.utc(2026, 9, 1),
      'periodTo': DateTime.utc(2026, 9, 30),
      'totalAmount': 0.0,
      'previousDue': 0.0,
      'amountPaid': 20.0, // Admin already recorded a part-payment
      'netPayable': -20.0,
    });
    await db.collection('bills').doc(octId).set({
      'customerId': 'c1',
      'periodFrom': DateTime.utc(2026, 10, 1),
      'periodTo': DateTime.utc(2026, 10, 31),
      'totalAmount': 0.0,
      'previousDue': 0.0,
      'amountPaid': 0.0,
      'netPayable': 0.0,
    });

    final count = await pricing.regenerateAllBills();

    expect(count, 2);
    final sept = (await db.collection('bills').doc(septId).get()).data()!;
    expect(sept['totalAmount'], 60.0);
    expect(sept['amountPaid'], 20.0); // payment preserved
    expect(sept['netPayable'], 40.0); // 60 - 20

    final oct = (await db.collection('bills').doc(octId).get()).data()!;
    expect(oct['totalAmount'], 60.0);
    expect(oct['previousDue'], 40.0); // picked up September's corrected total
    expect(oct['netPayable'], 100.0); // 60 + 40 - 0
  });
}
