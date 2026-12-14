import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// [DeliveryPlanningService.assignDefaultDeliveryBoy]: while there is exactly
/// one active delivery boy, every customer without one (or with a deactivated
/// or deleted one) goes to them, their rows follow, and the last week is
/// filled in.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService firestoreService;
  late DeliveryPlanningService planning;

  final today = DateTime(2026, 9, 25);
  final yesterday = DateTime(2026, 9, 24);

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

  Future<void> addBoy(String id, {bool active = true}) => db
      .collection('users')
      .doc(id)
      .set({'role': 'deliveryBoy', 'name': id, 'active': active});

  Future<void> addCustomer(String id, {String? boyId}) async {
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
    );
    await db.collection('customers').doc(id).set(c.toMap());
    final s = SubscriptionModel(
      id: '${id}_cow',
      customerId: id,
      milkType: MilkType.cow,
      quantityLitres: 1,
      frequency: 'daily',
      startDate: DateTime(2026, 1, 1),
    );
    await db.collection('subscriptions').doc(s.id).set(s.toMap());
  }

  Future<String?> assignedTo(String id) async =>
      (await db.collection('customers').doc(id).get())
          .data()!['assignedDeliveryBoyId'] as String?;

  test(
      'with one active delivery boy, unassigned customers get rows under them '
      'for the last week', () async {
    await addBoy('boy1');
    await addCustomer('c1');

    await planning.generateRecentDeliveries(today: today);

    expect(await assignedTo('c1'), 'boy1', reason: 'saved on the customer');
    for (var i = 0; i < DeliveryPlanningService.backfillDays; i++) {
      final day = DateTime(today.year, today.month, today.day - i);
      final list = await firestoreService.getDeliveriesForDate('boy1', day);
      expect(list, hasLength(1), reason: 'day -$i');
    }
  });

  test(
      'a customer of a deactivated or deleted boy moves, with their unmarked '
      'past rows; a delivered row keeps its boy', () async {
    await addBoy('boy1');
    await addBoy('old', active: false);
    await addCustomer('c1', boyId: 'old');
    await addCustomer('c2', boyId: 'gone'); // no users doc any more
    await planning.generateDeliveries(
        from: yesterday, to: today, customer: null, today: today);
    // Both move on the same run, and get their rows under the default boy.
    expect(await assignedTo('c1'), 'boy1');
    expect(await assignedTo('c2'), 'boy1');
    expect(await firestoreService.getDeliveriesForDate('boy1', yesterday),
        hasLength(2));
  });

  test('existing rows under an old boy follow the customer to the default one',
      () async {
    await addBoy('old');
    await addCustomer('c1', boyId: 'old');
    await planning.generateDeliveries(from: yesterday, to: today, today: today);
    await firestoreService.markDelivery(DeliveryModel(
      customerId: 'c1',
      date: yesterday,
      milkType: MilkType.cow,
      quantityLitres: 1,
      rateApplied: 60,
      status: DeliveryStatus.delivered,
      deliveryBoyId: 'old',
    ));
    // The old boy leaves and a new one joins.
    await db.collection('users').doc('old').update({'active': false});
    await addBoy('boy1');

    await planning.refreshCustomer('c1', today: today);

    expect(await assignedTo('c1'), 'boy1');
    final todayRows =
        await firestoreService.getDeliveriesForDate('boy1', today);
    expect(todayRows, hasLength(1));
    final old = await firestoreService.getDeliveriesForDate('old', yesterday);
    expect(old.single.status, DeliveryStatus.delivered,
        reason: 'a delivered row is history and keeps its boy');
  });

  test('with two active delivery boys nothing is assigned automatically',
      () async {
    await addBoy('boy1');
    await addBoy('boy2');
    await addCustomer('c1');

    await planning.generateRecentDeliveries(today: today);

    expect(await assignedTo('c1'), isNull);
    expect(
        await db.collection('deliveries').get().then((s) => s.docs), isEmpty);
  });

  test('a customer already on the default boy is not rewritten', () async {
    await addBoy('boy1');
    await addCustomer('c1', boyId: 'boy1');
    final result = await planning
        .assignDefaultDeliveryBoy(await firestoreService.getAllCustomers());
    expect(result.reassigned, isEmpty);
  });
}
