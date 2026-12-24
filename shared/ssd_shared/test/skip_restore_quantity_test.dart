import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// A skipped entry is stored with 0 L; undoing the skip must bring its real
/// quantity back ([DeliveryPlanningService.quantityToRestore]).
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService firestore;
  late DeliveryPlanningService planning;
  final day = DateTime(2026, 9, 25);

  setUp(() {
    db = FakeFirebaseFirestore();
    firestore = FirestoreService(firestore: db);
    planning = DeliveryPlanningService(
      firestoreService: firestore,
      pricingService: PricingService(firestore: db),
      firestore: db,
    );
  });

  DeliveryModel row({
    double qty = 0,
    double? before,
    DeliveryStatus status = DeliveryStatus.skipped,
    DeliverySlot slot = DeliverySlot.morning,
    String customerId = 'c1',
  }) =>
      DeliveryModel(
        customerId: customerId,
        date: day,
        milkType: MilkType.cow,
        quantityLitres: qty,
        quantityBeforeSkip: before,
        rateApplied: 60,
        status: status,
        deliveryBoyId: 'boy1',
        timeSlot: slot,
      );

  Future<void> subscribe(double qty,
      {DeliverySlot slot = DeliverySlot.morning}) async {
    final id = SubscriptionModel.idFor('c1', MilkType.cow, slot);
    await db.collection('subscriptions').doc(id).set(SubscriptionModel(
          id: id,
          customerId: 'c1',
          milkType: MilkType.cow,
          quantityLitres: qty,
          frequency: 'daily',
          startDate: DateTime(2026, 1, 1),
          timeSlot: slot.name,
        ).toMap());
  }

  DeliveryExceptionModel exception(ExceptionType type, {double? qty}) =>
      DeliveryExceptionModel(
        customerId: 'c1',
        date: day,
        type: type,
        milkType: MilkType.cow,
        requestedQty: qty,
        approvedBy: 'admin1',
      );

  Future<DeliveryModel> stored() async => DeliveryModel.fromFirestore(await db
      .collection('deliveries')
      .doc(DeliveryModel.idFor('c1', day, MilkType.cow))
      .get());

  test('an existing quantity is kept', () async {
    await subscribe(5);
    expect(await planning.quantityToRestore(row(qty: 2)), 2);
  });

  test('the quantity from before the skip wins over the subscription',
      () async {
    await subscribe(5);
    await firestore.saveDelivery(row(before: 2));
    expect((await stored()).quantityLitres, 0);
    expect(await planning.quantityToRestore(await stored()), 2);
  });

  test('an old skipped row falls back to the subscription for its slot',
      () async {
    await subscribe(1.5);
    await subscribe(3, slot: DeliverySlot.evening);
    expect(await planning.quantityToRestore(row()), 1.5);
    expect(
        await planning.quantityToRestore(row(slot: DeliverySlot.evening)), 3);
  });

  test('the fallback uses an approved quantity change under the skip',
      () async {
    await subscribe(1);
    await firestore.saveExceptions([
      exception(ExceptionType.quantityChange, qty: 4),
      exception(ExceptionType.skip),
    ]);
    expect(await planning.quantityToRestore(row()), 4);
  });

  test('unknown quantity is 0, so the caller has to ask', () async {
    expect(await planning.quantityToRestore(row()), 0);
  });

  test('a row generated as skipped remembers its quantity, even if the '
      'subscription changes later', () async {
    final customer = CustomerModel(
      id: 'c1',
      name: 'Customer',
      mobile: '9999999999',
      societyName: 'Green Valley',
      blockName: 'A',
      floor: '1',
      flatNumber: '101',
      landmark: '',
      finalAddress: '',
      milkTypes: const [MilkType.cow],
      active: true,
      assignedDeliveryBoyId: 'boy1',
    );
    await db.collection('customers').doc('c1').set(customer.toMap());
    await subscribe(2);
    await firestore.saveExceptions([exception(ExceptionType.skip)]);
    await planning.generateDeliveries(from: day, to: day, today: day);
    await subscribe(7);

    final r = await stored();
    expect(r.status, DeliveryStatus.skipped);
    expect(r.quantityLitres, 0);
    expect(await planning.quantityToRestore(r), 2);
  });

  test('marking delivered clears the remembered quantity', () async {
    await firestore.saveDelivery(row(before: 2));
    await firestore.saveDelivery(row(qty: 2, status: DeliveryStatus.delivered));
    expect((await stored()).quantityBeforeSkip, isNull);
    expect((await stored()).amount, 120);
  });

  test('the 0 L list has only delivered entries with 0 L', () async {
    await firestore.saveDelivery(row(status: DeliveryStatus.delivered));
    await firestore.saveDelivery(row(customerId: 'c2')); // skipped
    await firestore.saveDelivery(
        row(customerId: 'c3', qty: 1, status: DeliveryStatus.delivered));
    final list = await firestore.getZeroLitreDelivered();
    expect(list.map((d) => d.customerId), ['c1']);
  });
}
