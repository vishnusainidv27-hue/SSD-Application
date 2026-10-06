import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService firestoreService;
  late PricingService pricingService;
  late DeliveryPlanningService planningService;

  setUp(() async {
    db = FakeFirebaseFirestore();
    firestoreService = FirestoreService(firestore: db);
    pricingService = PricingService(firestore: db);
    planningService = DeliveryPlanningService(
      firestoreService: firestoreService,
      pricingService: pricingService,
      firestore: db,
    );
    // Rate 60 from 1 Jan, changed to 65 from 10 Jan.
    await pricingService.setNewRate(
        milkType: MilkType.cow,
        ratePerLitre: 60,
        effectiveFrom: DateTime(2026, 1, 1),
        changedBy: 'admin1');
    await pricingService.setNewRate(
        milkType: MilkType.cow,
        ratePerLitre: 65,
        effectiveFrom: DateTime(2026, 1, 10),
        changedBy: 'admin1');
  });

  Future<CustomerModel> customer({
    String id = 'c1',
    String? boyId = 'boy1',
    DateTime? startDate,
  }) async {
    final c = CustomerModel(
      id: id,
      name: 'Customer $id',
      mobile: '9999999999',
      societyName: 'Green Valley',
      blockName: 'A',
      floor: '1',
      flatNumber: '101',
      landmark: '',
      finalAddress: '',
      milkTypes: const [MilkType.cow],
      assignedDeliveryBoyId: boyId,
    );
    await db.collection('customers').doc(c.id).set(c.toMap());
    await db.collection('subscriptions').doc('${id}_cow').set(SubscriptionModel(
          id: '${id}_cow',
          customerId: id,
          milkType: MilkType.cow,
          quantityLitres: 1,
          frequency: 'daily',
          startDate: startDate ?? DateTime(2026, 1, 8),
        ).toMap());
    return c;
  }

  test('a backdated start creates one row per day, each at that day\'s rate',
      () async {
    final c = await customer();

    final created = await planningService.generateDeliveries(
      from: DateTime(2026, 1, 8),
      to: DateTime(2026, 1, 11),
      customer: c,
    );

    expect(created, 4);
    final rows = await firestoreService.watchDeliveries('c1').first;
    rows.sort((a, b) => a.date.compareTo(b.date));
    expect(rows.map((r) => r.date.day), [8, 9, 10, 11]);
    expect(rows.map((r) => r.rateApplied), [60, 60, 65, 65]);
    expect(rows.every((r) => r.status == DeliveryStatus.pending), isTrue);
  });

  test('running it again creates nothing, so a real mark is never reset',
      () async {
    final c = await customer();
    await planningService.generateDeliveries(
        from: DateTime(2026, 1, 8), to: DateTime(2026, 1, 9), customer: c);

    // Admin marks one day, then the backfill runs again.
    await firestoreService.markDelivery(DeliveryModel(
      customerId: 'c1',
      date: DateTime(2026, 1, 8),
      milkType: MilkType.cow,
      quantityLitres: 1,
      rateApplied: 60,
      status: DeliveryStatus.delivered,
      deliveryBoyId: 'boy1',
    ));
    final again = await planningService.generateDeliveries(
        from: DateTime(2026, 1, 8), to: DateTime(2026, 1, 9), customer: c);

    expect(again, 0);
    final marked = await db
        .collection('deliveries')
        .doc(DeliveryModel.idFor('c1', DateTime(2026, 1, 8), MilkType.cow))
        .get();
    expect(marked.data()!['status'], 'delivered');
  });

  test('a customer with no delivery boy gets no rows', () async {
    final c = await customer(boyId: null);

    final created = await planningService.generateDeliveries(
        from: DateTime(2026, 1, 8), to: DateTime(2026, 1, 11), customer: c);

    expect(created, 0);
  });
}
