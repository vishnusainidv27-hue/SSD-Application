import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  test('closes an orphaned open record, leaving the newest one current',
      () async {
    final db = FakeFirebaseFirestore();
    final pricing = PricingService(firestore: db);
    // Reproduces the real leftover state on ssd-farm: before today's
    // pricesFor fix, setNewRate's own close pass couldn't find a legacy
    // no-close record either (same root cause), so both ended up open. Built
    // directly here (not via setNewRate, which now self-heals this on its
    // own) to test the one-time repair in isolation.
    await db.collection('priceList').doc('cow_legacy').set({
      'milkType': 'cow',
      'ratePerLitre': 65,
      'effectiveFrom': DateTime.utc(2026, 9, 23),
      'effectiveTo': null,
      'changedBy': 'admin1',
    });
    await db.collection('priceList').doc('cow_current').set({
      'milkType': 'cow',
      'ratePerLitre': 65,
      'effectiveFrom': DateTime.utc(2026, 10, 1),
      'effectiveTo': null,
      'changedBy': 'admin1',
    });

    final closed = await pricing.closeDuplicateOpenPrices();

    expect(closed, 1);
    final legacy =
        (await db.collection('priceList').doc('cow_legacy').get()).data()!;
    expect(legacy['effectiveTo'], isNotNull);
    expect(PriceModel.fromFirestore(
            await db.collection('priceList').doc('cow_legacy').get())
        .effectiveTo,
        DateTime(2026, 9, 30));

    // Still exactly one rate in effect on every date — no gap, no overlap.
    final prices = await pricing.pricesFor(MilkType.cow);
    for (var d = 23; d <= 30; d++) {
      expect(PricingService.rateFor(prices, DateTime(2026, 9, d))?.ratePerLitre,
          65);
    }
    expect(PricingService.rateFor(prices, DateTime(2026, 10, 1))?.ratePerLitre,
        65);
  });

  test('leaves single records and already-closed records alone', () async {
    final db = FakeFirebaseFirestore();
    final pricing = PricingService(firestore: db);
    await pricing.setNewRate(
        milkType: MilkType.cow,
        ratePerLitre: 60,
        effectiveFrom: DateTime(2026, 1, 1),
        changedBy: 'admin1');
    await pricing.setNewRate(
        milkType: MilkType.cow,
        ratePerLitre: 65,
        effectiveFrom: DateTime(2026, 6, 1),
        changedBy: 'admin1');

    final closed = await pricing.closeDuplicateOpenPrices();

    expect(closed, 0);
  });

  test('a genuine rate change between duplicates is preserved, not averaged',
      () async {
    final db = FakeFirebaseFirestore();
    final pricing = PricingService(firestore: db);
    await db.collection('priceList').doc('old').set({
      'milkType': 'buffalo',
      'ratePerLitre': 80,
      'effectiveFrom': DateTime.utc(2026, 8, 1),
      'effectiveTo': null,
      'changedBy': 'admin1',
    });
    await db.collection('priceList').doc('new').set({
      'milkType': 'buffalo',
      'ratePerLitre': 90,
      'effectiveFrom': DateTime.utc(2026, 9, 1),
      'effectiveTo': null,
      'changedBy': 'admin1',
    });

    final closed = await pricing.closeDuplicateOpenPrices();

    expect(closed, 1);
    final prices = await pricing.pricesFor(MilkType.buffalo);
    expect(PricingService.rateFor(prices, DateTime(2026, 8, 15))?.ratePerLitre,
        80);
    expect(PricingService.rateFor(prices, DateTime(2026, 9, 15))?.ratePerLitre,
        90);
  });
}
