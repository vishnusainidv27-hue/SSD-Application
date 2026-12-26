import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// [DeliveryPlanningService.syncDeliveries]: rows that already exist follow
/// the customer's current setup, deactivated customers leave the list without
/// any row being deleted, and marked / Admin-corrected / past rows are kept.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService firestoreService;
  late PricingService pricingService;
  late DeliveryPlanningService planning;

  final today = DateTime(2026, 9, 25);
  final yesterday = DateTime(2026, 9, 24);
  final tomorrow = DateTime(2026, 9, 26);

  setUp(() async {
    db = FakeFirebaseFirestore();
    firestoreService = FirestoreService(firestore: db);
    pricingService = PricingService(firestore: db);
    planning = DeliveryPlanningService(
      firestoreService: firestoreService,
      pricingService: pricingService,
      firestore: db,
    );
    for (final t in MilkType.values) {
      await pricingService.setNewRate(
          milkType: t,
          ratePerLitre: t == MilkType.cow ? 60 : 70,
          effectiveFrom: DateTime(2026, 1, 1),
          changedBy: 'admin1');
    }
  });

  CustomerModel customer({
    bool active = true,
    String? boyId = 'boy1',
    List<MilkType> milk = const [MilkType.cow],
  }) =>
      CustomerModel(
        id: 'c1',
        name: 'Customer',
        mobile: '9999999999',
        societyName: 'Green Valley',
        blockName: 'A',
        floor: '1',
        flatNumber: '101',
        landmark: '',
        finalAddress: '',
        milkTypes: milk,
        active: active,
        assignedDeliveryBoyId: boyId,
      );

  SubscriptionModel sub(MilkType type, double qty) => SubscriptionModel(
        id: 'c1_${type.name}',
        customerId: 'c1',
        milkType: type,
        quantityLitres: qty,
        frequency: 'daily',
        startDate: DateTime(2026, 1, 1),
      );

  Future<void> save(CustomerModel c, List<SubscriptionModel> subs) async {
    await db.collection('customers').doc(c.id).set(c.toMap());
    final old = await db.collection('subscriptions').get();
    for (final d in old.docs) {
      await d.reference.delete();
    }
    for (final s in subs) {
      await db.collection('subscriptions').doc(s.id).set(s.toMap());
    }
  }

  Future<Map<String, dynamic>> raw(DateTime day, MilkType t) async =>
      (await db
              .collection('deliveries')
              .doc(DeliveryModel.idFor('c1', day, t))
              .get())
          .data()!;

  Future<void> generate(DateTime from, DateTime to) =>
      planning.generateDeliveries(from: from, to: to, today: today);

  test('a quantity change reaches the row already made for today', () async {
    await save(customer(), [sub(MilkType.cow, 1)]);
    await generate(today, today);
    expect((await raw(today, MilkType.cow))['quantityLitres'], 1);

    await save(customer(), [sub(MilkType.cow, 2.5)]);
    await planning.refreshCustomer('c1', today: today);

    final row = await raw(today, MilkType.cow);
    expect(row['quantityLitres'], 2.5);
    expect(row['status'], 'pending');
  });

  test('a quantity change also reaches unmarked past days since the start date, '
      'but not marked ones', () async {
    final twoDaysAgo = DateTime(2026, 9, 23);
    await save(customer(), [sub(MilkType.cow, 7)]);
    await generate(twoDaysAgo, today);
    // Two days ago was delivered at 7 L; yesterday was never marked.
    await firestoreService.markDelivery(DeliveryModel(
      customerId: 'c1',
      date: twoDaysAgo,
      milkType: MilkType.cow,
      quantityLitres: 7,
      rateApplied: 60,
      status: DeliveryStatus.delivered,
      deliveryBoyId: 'boy1',
    ));

    await save(customer(), [sub(MilkType.cow, 6)]);
    await planning.refreshCustomer('c1', today: today);

    expect((await raw(twoDaysAgo, MilkType.cow))['quantityLitres'], 7,
        reason: 'delivered is history');
    expect((await raw(yesterday, MilkType.cow))['quantityLitres'], 6);
    expect((await raw(today, MilkType.cow))['quantityLitres'], 6);
  });

  test('a milk type change hides the old line and adds the new one', () async {
    await save(customer(), [sub(MilkType.cow, 1)]);
    await generate(today, today);

    await save(customer(milk: [MilkType.buffalo]), [sub(MilkType.buffalo, 1)]);
    await planning.refreshCustomer('c1', today: today);

    final cow = await raw(today, MilkType.cow);
    expect(cow['removed'], true, reason: 'kept in Firestore, not deleted');
    expect(cow['quantityLitres'], 0);
    final buffalo = await raw(today, MilkType.buffalo);
    expect(buffalo['status'], 'pending');
    expect(buffalo['rateApplied'], 70);

    final list = await firestoreService.getDeliveriesForDate('boy1', today);
    expect(list.map((d) => d.milkType), [MilkType.buffalo]);
  });

  test('deactivating removes the customer from today and later, '
      'reactivating brings them back', () async {
    await save(customer(), [sub(MilkType.cow, 1)]);
    await generate(today, tomorrow);

    await save(customer(active: false), [sub(MilkType.cow, 1)]);
    await planning.refreshCustomer('c1', today: today);

    expect(await firestoreService.getDeliveriesForDate('boy1', today), isEmpty);
    expect(
        await firestoreService.getDeliveriesForDate('boy1', tomorrow), isEmpty);
    expect((await db.collection('deliveries').get()).docs, hasLength(2),
        reason: 'nothing is deleted');
    expect((await raw(today, MilkType.cow))['remark'],
        'Removed from list: customer deactivated');

    await save(customer(), [sub(MilkType.cow, 1)]);
    await planning.refreshCustomer('c1', today: today);

    final back = await firestoreService.getDeliveriesForDate('boy1', today);
    expect(back, hasLength(1));
    expect(back.single.status, DeliveryStatus.pending);
    expect(back.single.quantityLitres, 1);
    expect(back.single.remark, isNull);
  });

  test('a delivery boy change moves the unmarked row to the new boy', () async {
    await save(customer(), [sub(MilkType.cow, 1)]);
    await generate(today, today);

    await save(customer(boyId: 'boy2'), [sub(MilkType.cow, 1)]);
    await planning.refreshCustomer('c1', today: today);

    expect(await firestoreService.getDeliveriesForDate('boy1', today), isEmpty);
    expect(await firestoreService.getDeliveriesForDate('boy2', today),
        hasLength(1));
  });

  test('delivered rows, Admin corrections and past days are never changed',
      () async {
    await save(customer(), [sub(MilkType.cow, 1)]);
    await generate(yesterday, tomorrow);

    // Today: delivered by the boy. Tomorrow: Admin set 3 L by hand.
    final todayRow = DeliveryModel.fromFirestore(await db
        .collection('deliveries')
        .doc(DeliveryModel.idFor('c1', today, MilkType.cow))
        .get());
    await firestoreService.markDelivery(DeliveryModel(
      customerId: 'c1',
      date: today,
      milkType: MilkType.cow,
      quantityLitres: todayRow.quantityLitres,
      rateApplied: todayRow.rateApplied,
      status: DeliveryStatus.delivered,
      deliveryBoyId: 'boy1',
    ));
    await firestoreService.saveDelivery(DeliveryModel(
      customerId: 'c1',
      date: tomorrow,
      milkType: MilkType.cow,
      quantityLitres: 3,
      rateApplied: 60,
      status: DeliveryStatus.pending,
      deliveryBoyId: 'boy1',
    ));

    await save(customer(active: false), [sub(MilkType.cow, 5)]);
    await planning.refreshCustomer('c1', today: today);

    final past = await raw(yesterday, MilkType.cow);
    expect(past['removed'], isNot(true));
    expect(past['quantityLitres'], 1);
    final delivered = await raw(today, MilkType.cow);
    expect(delivered['status'], 'delivered');
    expect(delivered['removed'], isNot(true));
    final edited = await raw(tomorrow, MilkType.cow);
    expect(edited['quantityLitres'], 3);
    expect(edited['removed'], isNot(true));
  });

  test('an approved skip added later turns an existing row into skipped',
      () async {
    await save(customer(), [sub(MilkType.cow, 1)]);
    await generate(tomorrow, tomorrow);

    await firestoreService.saveExceptions([
      DeliveryExceptionModel(
        customerId: 'c1',
        date: tomorrow,
        type: ExceptionType.skip,
        approvedBy: 'admin1',
      ),
    ]);
    await planning.syncDeliveries(
        from: tomorrow, to: tomorrow, customer: customer(), today: today);
    expect((await raw(tomorrow, MilkType.cow))['status'], 'skipped');

    final skip = (await firestoreService.watchExceptions('c1').first).single;
    await firestoreService.deleteException(skip.id);
    await planning.syncDeliveries(
        from: tomorrow, to: tomorrow, customer: customer(), today: today);
    final row = await raw(tomorrow, MilkType.cow);
    expect(row['status'], 'pending');
    expect(row['quantityLitres'], 1);
  });

  test('a tracking refresh (all customers) hides a deactivated customer',
      () async {
    await save(customer(), [sub(MilkType.cow, 1)]);
    await generate(today, today);
    await save(customer(active: false), [sub(MilkType.cow, 1)]);

    await generate(today, today);

    expect(await firestoreService.watchAllDeliveriesForDate(today).first,
        isEmpty);
    expect((await db.collection('deliveries').get()).docs, hasLength(1));
  });

  test("Admin's extra delivery survives a mark and its undo", () async {
    // An extra delivery Admin added: not in any subscription.
    final extra = DeliveryModel(
      customerId: 'c1',
      date: today,
      milkType: MilkType.buffalo,
      quantityLitres: 2,
      rateApplied: 70,
      status: DeliveryStatus.pending,
      deliveryBoyId: 'boy1',
    );
    await firestoreService.saveDelivery(extra);
    final marked = extra.markedByDeliveryBoy(DeliveryStatus.delivered,
        deliveryBoyId: 'boy1', givenLitres: 1);
    await firestoreService.markDelivery(marked);
    await firestoreService.unmarkDelivery(marked);

    await planning.syncDeliveries(
        from: today, to: today, customer: customer(), today: today);
    final row = (await firestoreService.getDeliveries('c1')).single;
    expect(row.status, DeliveryStatus.pending);
    expect(row.quantityLitres, 2);
    expect(row.plannedLitres, isNull);
  });
}
