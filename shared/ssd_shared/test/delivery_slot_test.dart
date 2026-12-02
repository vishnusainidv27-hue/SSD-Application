import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  final day = DateTime(2026, 9, 25);

  SubscriptionModel sub(String timeSlot,
          {MilkType milkType = MilkType.cow, double qty = 1}) =>
      SubscriptionModel(
        id: SubscriptionModel.idFor(
            'c1', milkType, DeliverySlot.fromName(timeSlot)),
        customerId: 'c1',
        milkType: milkType,
        quantityLitres: qty,
        frequency: 'daily',
        startDate: DateTime(2026, 1, 1),
        timeSlot: timeSlot,
      );

  group('subscription time slot', () {
    test('defaults to morning when not chosen', () {
      expect(sub(SubscriptionModel.defaultTimeSlot).slot, DeliverySlot.morning);
    });

    test('evening maps to the evening slot, with its own id', () {
      expect(sub('evening').slot, DeliverySlot.evening);
      expect(SubscriptionModel.idFor('c1', MilkType.cow, DeliverySlot.morning),
          'c1_cow');
      expect(SubscriptionModel.idFor('c1', MilkType.cow, DeliverySlot.evening),
          'c1_cow_evening');
    });

    test('a record written before time slots reads back as morning', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('subscriptions').doc('c1_cow').set({
        'customerId': 'c1',
        'milkType': 'cow',
        'quantityLitres': 1,
        'frequency': 'daily',
        'startDate': DateTime(2026, 1, 1),
        'active': true,
      });
      final doc = await db.collection('subscriptions').doc('c1_cow').get();
      expect(SubscriptionModel.fromFirestore(doc).timeSlot, 'morning');
    });
  });

  group('plannedDeliveriesForDate with time slots', () {
    test('each subscription is planned in its own slot at its own quantity', () {
      final plan = plannedDeliveriesForDate(
        subscriptions: [
          sub('morning', milkType: MilkType.cow, qty: 1),
          sub('evening', milkType: MilkType.buffalo, qty: 0.5),
        ],
        exceptions: const [],
        date: day,
      );
      expect(plan.map((p) => (p.milkType, p.slot, p.quantityLitres)).toList(), [
        (MilkType.cow, DeliverySlot.morning, 1.0),
        (MilkType.buffalo, DeliverySlot.evening, 0.5),
      ]);
    });
  });

  group('delivery ids', () {
    test('morning keeps the original id, evening gets a suffix', () {
      expect(DeliveryModel.idFor('c1', day, MilkType.cow),
          'c1_20260925_cow');
      expect(DeliveryModel.idFor('c1', day, MilkType.cow, DeliverySlot.morning),
          'c1_20260925_cow');
      expect(DeliveryModel.idFor('c1', day, MilkType.cow, DeliverySlot.evening),
          'c1_20260925_cow_evening');
    });
  });

  group('planning a customer with a morning and an evening subscription', () {
    late FakeFirebaseFirestore db;
    late DeliveryPlanningService planner;

    setUp(() async {
      db = FakeFirebaseFirestore();
      final firestore = FirestoreService(firestore: db);
      final pricing = PricingService(firestore: db);
      await pricing.setNewRate(
          milkType: MilkType.cow,
          ratePerLitre: 60,
          effectiveFrom: DateTime(2026, 1, 1),
          changedBy: 'admin1');
      planner = DeliveryPlanningService(
          firestoreService: firestore,
          pricingService: pricing,
          firestore: db);
      final c = CustomerModel(
        id: 'c1',
        name: 'Asha',
        mobile: '9999999999',
        societyName: 'Green Valley',
        blockName: 'A',
        floor: '1',
        flatNumber: '101',
        landmark: '',
        finalAddress: '',
        milkTypes: const [MilkType.cow],
        assignedDeliveryBoyId: 'boy1',
      );
      await db.collection('customers').doc('c1').set(c.toMap());
      await db.collection('subscriptions').doc('c1_cow').set(
          sub('morning').toMap());
      await db.collection('subscriptions').doc('c1_cow_evening').set(
          sub('evening').toMap());
    });

    test('creates a morning and an evening row for the same day', () async {
      final created = await planner.generateDeliveriesForDate(day);

      expect(created, 2);
      final morning = await db.collection('deliveries')
          .doc('c1_20260925_cow').get();
      final evening = await db.collection('deliveries')
          .doc('c1_20260925_cow_evening').get();
      expect(morning.data()!['timeSlot'], 'morning');
      expect(evening.data()!['timeSlot'], 'evening');
    });

    test('marking the evening row leaves the morning row untouched', () async {
      await planner.generateDeliveriesForDate(day);
      final firestore = FirestoreService(firestore: db);

      await firestore.markDelivery(DeliveryModel(
        customerId: 'c1',
        date: day,
        milkType: MilkType.cow,
        quantityLitres: 1,
        rateApplied: 60,
        status: DeliveryStatus.delivered,
        deliveryBoyId: 'boy1',
        timeSlot: DeliverySlot.evening,
      ));

      final morning = await db.collection('deliveries')
          .doc('c1_20260925_cow').get();
      final evening = await db.collection('deliveries')
          .doc('c1_20260925_cow_evening').get();
      expect(morning.data()!['status'], 'pending');
      expect(evening.data()!['status'], 'delivered');
    });
  });
}
