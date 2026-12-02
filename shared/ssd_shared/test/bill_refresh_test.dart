import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// [PricingService.refreshBills]: when Admin changes one day (e.g. a past
/// day's quantity), the bill for that day's period, and every later bill,
/// follows straight away. Payments are kept and no new bill is created.
void main() {
  late FakeFirebaseFirestore db;
  late PricingService pricing;
  late FirestoreService firestore;

  final sept = (DateTime(2026, 9, 1), DateTime(2026, 9, 30));
  final oct = (DateTime(2026, 10, 1), DateTime(2026, 10, 31));

  DeliveryModel day(DateTime date, double qty) => DeliveryModel(
        customerId: 'c1',
        date: date,
        milkType: MilkType.cow,
        quantityLitres: qty,
        rateApplied: 60,
        status: DeliveryStatus.delivered,
      );

  Future<Map<String, dynamic>> bill((DateTime, DateTime) p) async => (await db
          .collection('bills')
          .doc(PricingService.billIdFor('c1', p.$1, p.$2))
          .get())
      .data()!;

  setUp(() async {
    db = FakeFirebaseFirestore();
    pricing = PricingService(firestore: db);
    firestore = FirestoreService(firestore: db);
    // Delivered 1 L on 5 Sep and 1 L on 5 Oct, at ₹60/L; both months billed.
    await firestore.saveDelivery(day(DateTime(2026, 9, 5), 1));
    await firestore.saveDelivery(day(DateTime(2026, 10, 5), 1));
    await pricing.generateBill(
        customerId: 'c1', periodFrom: sept.$1, periodTo: sept.$2);
    await pricing.generateBill(
        customerId: 'c1', periodFrom: oct.$1, periodTo: oct.$2);
    // A ₹20 part-payment against September.
    await db
        .collection('bills')
        .doc(PricingService.billIdFor('c1', sept.$1, sept.$2))
        .update({'amountPaid': 20.0, 'netPayable': 40.0});
  });

  test('changing a past day\'s quantity updates that bill and the later one',
      () async {
    expect((await bill(sept))['totalAmount'], 60);

    // Admin corrects 5 Sep from 1 L to 1.5 L.
    await firestore.saveDelivery(day(DateTime(2026, 9, 5), 1.5));
    final n = await pricing.refreshBills('c1', DateTime(2026, 9, 5));

    expect(n, 2, reason: 'September and October (previous due) both change');
    final s = await bill(sept);
    expect(s['totalAmount'], 90);
    expect(s['amountPaid'], 20, reason: 'payment kept');
    expect(s['netPayable'], 70);
    final o = await bill(oct);
    expect(o['previousDue'], 70, reason: "October carries September's due");
    expect(o['netPayable'], 130);
  });

  test('a change in October leaves September alone', () async {
    await firestore.saveDelivery(day(DateTime(2026, 10, 5), 2));
    final n = await pricing.refreshBills('c1', DateTime(2026, 10, 5));

    expect(n, 1);
    expect((await bill(sept))['totalAmount'], 60);
    expect((await bill(oct))['totalAmount'], 120);
  });

  test('marking a billed day not delivered takes it off the bill', () async {
    await firestore.saveDelivery(DeliveryModel(
      customerId: 'c1',
      date: DateTime(2026, 10, 5),
      milkType: MilkType.cow,
      quantityLitres: 1,
      rateApplied: 60,
      status: DeliveryStatus.notDelivered,
    ));
    await pricing.refreshBills('c1', DateTime(2026, 10, 5));
    expect((await bill(oct))['totalAmount'], 0);
  });

  test('a day with no bill yet creates none', () async {
    await firestore.saveDelivery(day(DateTime(2026, 11, 5), 1));
    final n = await pricing.refreshBills('c1', DateTime(2026, 11, 5));

    expect(n, 0);
    expect((await db.collection('bills').get()).docs.length, 2);
  });
}
