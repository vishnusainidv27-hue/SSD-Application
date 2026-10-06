import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  // A price saved before grades existed: no `grade` field at all.
  Future<void> legacyPrice(FakeFirebaseFirestore db) async {
    await db.collection('priceList').doc('cow_legacy').set({
      'milkType': 'cow',
      'ratePerLitre': 60,
      'effectiveFrom': DateTime.utc(2026, 1, 1),
      'effectiveTo': null,
      'changedBy': 'admin1',
    });
  }

  test('a price saved before grades existed is still found for Standard', () async {
    final db = FakeFirebaseFirestore();
    await legacyPrice(db);
    final pricing = PricingService(firestore: db);

    final prices = await pricing.pricesFor(MilkType.cow);

    expect(prices, hasLength(1));
    expect(prices.single.ratePerLitre, 60);
  });

  test('re-pricing fixes delivery rows saved at 0 and leaves other rows alone',
      () async {
    final db = FakeFirebaseFirestore();
    await legacyPrice(db);
    final pricing = PricingService(firestore: db);
    final planner = DeliveryPlanningService(
      firestoreService: FirestoreService(firestore: db),
      pricingService: pricing,
      firestore: db,
    );
    await db.collection('deliveries').doc('c1_20260920_cow').set({
      'customerId': 'c1',
      'date': DateTime.utc(2026, 9, 20),
      'milkType': 'cow',
      'quantityLitres': 1.0,
      'rateApplied': 0.0,
      'status': 'delivered',
    });
    await db.collection('deliveries').doc('c1_20260920_buffalo').set({
      'customerId': 'c1',
      'date': DateTime.utc(2026, 9, 20),
      'milkType': 'buffalo',
      'quantityLitres': 1.0,
      'rateApplied': 0.0,
      'status': 'delivered',
    });
    await db.collection('deliveries').doc('c2_20260920_cow').set({
      'customerId': 'c2',
      'date': DateTime.utc(2026, 9, 20),
      'milkType': 'cow',
      'quantityLitres': 1.0,
      'rateApplied': 62.0,
      'status': 'delivered',
    });

    final fixed = await planner.repriceZeroRateDeliveries();

    expect(fixed, 1); // buffalo has no price, so it stays 0
    final cow = await db.collection('deliveries').doc('c1_20260920_cow').get();
    expect(cow.data()!['rateApplied'], 60);
    final buffalo =
        await db.collection('deliveries').doc('c1_20260920_buffalo').get();
    expect(buffalo.data()!['rateApplied'], 0);
    final other = await db.collection('deliveries').doc('c2_20260920_cow').get();
    expect(other.data()!['rateApplied'], 62);
  });
}
