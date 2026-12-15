import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// [DeliveryPlanningService.generateTodayForDeliveryBoy]: the Delivery Boy App
/// builds its own day from 12 AM, without waiting for the Admin app.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService firestoreService;
  late DeliveryPlanningService planning;

  final today = DateTime(2026, 9, 25);

  setUp(() async {
    db = FakeFirebaseFirestore();
    firestoreService = FirestoreService(firestore: db);
    final pricingService = PricingService(firestore: db);
    planning = DeliveryPlanningService(
      firestoreService: firestoreService,
      pricingService: pricingService,
      firestore: db,
    );
    await pricingService.setNewRate(
        milkType: MilkType.cow,
        ratePerLitre: 60,
        effectiveFrom: DateTime(2026, 1, 1),
        changedBy: 'admin1');
  });

  Future<void> addCustomer(String id,
      {String? boyId = 'boy1', bool active = true, double litres = 2}) async {
    final c = CustomerModel(
      id: id,
      name: id,
      mobile: '9999999999',
      societyName: 'Green Valley',
      blockName: 'A',
      floor: '1',
      flatNumber: '101',
      landmark: '',
      finalAddress: '',
      milkTypes: const [MilkType.cow],
      assignedDeliveryBoyId: boyId,
      active: active,
    );
    await db.collection('customers').doc(id).set(c.toMap());
    final s = SubscriptionModel(
      id: '${id}_cow',
      customerId: id,
      milkType: MilkType.cow,
      quantityLitres: litres,
      frequency: 'daily',
      startDate: DateTime(2026, 1, 1),
    );
    await db.collection('subscriptions').doc(s.id).set(s.toMap());
  }

  test("creates today's rows for the boy's own active customers only",
      () async {
    await addCustomer('c1');
    await addCustomer('c2', active: false);
    await addCustomer('c3', boyId: 'boy2');

    final created =
        await planning.generateTodayForDeliveryBoy('boy1', today: today);

    expect(created, 1);
    final list = await firestoreService.getDeliveriesForDate('boy1', today);
    expect(list.single.customerId, 'c1');
    expect(list.single.status, DeliveryStatus.pending);
    expect(list.single.quantityLitres, 2);
    expect(list.single.rateApplied, 60);
    expect(await firestoreService.getDeliveriesForDate('boy2', today), isEmpty);
  });

  test('an approved skip is created as a skipped row with 0 L', () async {
    await addCustomer('c1');
    await firestoreService.saveExceptions([
      DeliveryExceptionModel(
          customerId: 'c1', date: today, type: ExceptionType.skip),
    ]);

    await planning.generateTodayForDeliveryBoy('boy1', today: today);

    final row =
        (await firestoreService.getDeliveriesForDate('boy1', today)).single;
    expect(row.status, DeliveryStatus.skipped);
    expect(row.quantityLitres, 0);
  });

  test('a row that already exists (marked) is never overwritten', () async {
    await addCustomer('c1');
    await planning.generateTodayForDeliveryBoy('boy1', today: today);
    final row =
        (await firestoreService.getDeliveriesForDate('boy1', today)).single;
    await firestoreService.markDelivery(DeliveryModel(
      customerId: 'c1',
      date: today,
      milkType: MilkType.cow,
      quantityLitres: 2,
      rateApplied: 60,
      status: DeliveryStatus.delivered,
      deliveryBoyId: 'boy1',
      timeSlot: row.timeSlot,
    ));

    final created =
        await planning.generateTodayForDeliveryBoy('boy1', today: today);

    expect(created, 0);
    expect(
        (await firestoreService.getDeliveriesForDate('boy1', today))
            .single
            .status,
        DeliveryStatus.delivered);
  });

  test('a mistaken mark can be changed and undone back to pending', () async {
    await addCustomer('c1');
    await planning.generateTodayForDeliveryBoy('boy1', today: today);
    var r = (await firestoreService.getDeliveriesForDate('boy1', today)).single;
    DeliveryModel mark(DeliveryStatus s, [String? remark]) => DeliveryModel(
          customerId: 'c1',
          date: today,
          milkType: MilkType.cow,
          quantityLitres: 2,
          rateApplied: 60,
          status: s,
          remark: remark,
          deliveryBoyId: 'boy1',
          timeSlot: r.timeSlot,
        );

    await firestoreService.markDelivery(mark(DeliveryStatus.delivered));
    await firestoreService
        .markDelivery(mark(DeliveryStatus.notDelivered, 'Gate locked'));
    r = (await firestoreService.getDeliveriesForDate('boy1', today)).single;
    expect(r.status, DeliveryStatus.notDelivered);
    expect(r.remark, 'Gate locked');

    await firestoreService.unmarkDelivery(r);
    r = (await firestoreService.getDeliveriesForDate('boy1', today)).single;
    expect(r.status, DeliveryStatus.pending);
    expect(r.remark, isNull);
    expect(r.markedAt, isNull);
    expect(r.quantityLitres, 2);
    expect(r.deliveryBoyId, 'boy1');
  });

  test(
      "final list for a day: existing rows win, the plan fills the rest, "
      "nothing is written", () async {
    await addCustomer('c1', litres: 2);
    await addCustomer('c2', litres: 1.5);
    await addCustomer('c3', boyId: 'boy2');
    final tomorrow = today.add(const Duration(days: 1));
    // Admin already changed c1's row for tomorrow to 3 L.
    await db
        .collection('deliveries')
        .doc(DeliveryModel.idFor('c1', tomorrow, MilkType.cow))
        .set(DeliveryModel(
          customerId: 'c1',
          date: tomorrow,
          milkType: MilkType.cow,
          quantityLitres: 3,
          rateApplied: 60,
          status: DeliveryStatus.pending,
          deliveryBoyId: 'boy1',
        ).toMap());

    final list = await planning.finalDayForDeliveryBoy('boy1', day: tomorrow);

    expect({for (final d in list) d.customerId: d.quantityLitres},
        {'c1': 3.0, 'c2': 1.5});
    expect((await db.collection('deliveries').get()).docs, hasLength(1));
  });
}
