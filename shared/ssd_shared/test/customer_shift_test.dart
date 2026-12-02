import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// [CustomerModel.shift]: the customer's delivery shift (default slot).
/// Existing customers without one read as Morning, a customer's own profile
/// edit can't change it, and moving the milk lines to the new shift moves
/// today's planned delivery with them.
void main() {
  CustomerModel customer({DeliverySlot shift = DeliverySlot.morning}) =>
      CustomerModel(
        id: 'c1',
        name: 'Asha Rao',
        mobile: '9876543210',
        societyName: 'Green Valley',
        blockName: 'A',
        floor: '2',
        flatNumber: '201',
        landmark: '',
        finalAddress: '',
        milkTypes: const [MilkType.cow],
        assignedDeliveryBoyId: 'boy1',
        shift: shift,
      );

  group('CustomerModel.shift', () {
    test('a customer saved before shifts existed reads as Morning', () async {
      final db = FakeFirebaseFirestore();
      final legacy = customer().toMap()..remove('shift');
      await db.collection('customers').doc('c1').set(legacy);

      final read = await FirestoreService(firestore: db).getCustomer('c1');
      expect(read!.shift, DeliverySlot.morning);
    });

    test('is saved and read back', () async {
      final db = FakeFirebaseFirestore();
      await db
          .collection('customers')
          .doc('c1')
          .set(customer(shift: DeliverySlot.evening).toMap());

      final raw = (await db.collection('customers').doc('c1').get()).data()!;
      expect(raw['shift'], 'evening');
      final read = await FirestoreService(firestore: db).getCustomer('c1');
      expect(read!.shift, DeliverySlot.evening);
    });

    test('copyWith keeps the shift', () {
      final c = customer(shift: DeliverySlot.evening).copyWith(name: 'New');
      expect(c.shift, DeliverySlot.evening);
    });

    test("a customer's own profile edit never changes their shift", () async {
      final db = FakeFirebaseFirestore();
      final service = FirestoreService(firestore: db);
      await db
          .collection('customers')
          .doc('c1')
          .set(customer(shift: DeliverySlot.evening).toMap());

      // Even a profile object claiming Morning leaves Admin's Evening alone.
      await service.updateOwnProfile(
          customer(shift: DeliverySlot.morning).copyWith(name: 'Asha K.'));

      final read = await service.getCustomer('c1');
      expect(read!.name, 'Asha K.');
      expect(read.shift, DeliverySlot.evening);
    });

    test('a legacy profile edit does not add a shift field', () async {
      final db = FakeFirebaseFirestore();
      final legacy = customer().toMap()..remove('shift');
      await db.collection('customers').doc('c1').set(legacy);

      await FirestoreService(firestore: db)
          .updateOwnProfile(customer().copyWith(name: 'Asha K.'));

      final raw = (await db.collection('customers').doc('c1').get()).data()!;
      expect(raw.containsKey('shift'), isFalse,
          reason: 'the Firestore rules compare shift; writing it is Admin-only');
    });
  });

  group('changing the shift moves the planned delivery', () {
    test('morning → evening: today\'s morning row leaves, evening row comes',
        () async {
      final db = FakeFirebaseFirestore();
      final firestoreService = FirestoreService(firestore: db);
      final pricingService = PricingService(firestore: db);
      final planning = DeliveryPlanningService(
        firestoreService: firestoreService,
        pricingService: pricingService,
        firestore: db,
      );
      final today = DateTime(2026, 9, 25);
      await pricingService.setNewRate(
          milkType: MilkType.cow,
          ratePerLitre: 60,
          effectiveFrom: DateTime(2026, 1, 1),
          changedBy: 'admin1');

      SubscriptionModel cow(DeliverySlot slot) => SubscriptionModel(
            id: SubscriptionModel.idFor('c1', MilkType.cow, slot),
            customerId: 'c1',
            milkType: MilkType.cow,
            quantityLitres: 1.5,
            frequency: 'daily',
            startDate: DateTime(2026, 1, 1),
            timeSlot: slot.name,
          );

      // Morning customer, today's row already made. (The login profile that
      // AuthService.createUserAccount makes in the real app.)
      await db.collection('users').doc('c1').set({
        'name': 'Asha Rao',
        'mobile': '9876543210',
        'role': 'customer',
        'active': true,
      });
      final morning = customer();
      await firestoreService.createCustomer(morning, [cow(DeliverySlot.morning)]);
      await planning.generateDeliveries(
          from: today, to: today, customer: morning, today: today);

      // Admin switches the shift to Evening: the line moves with it (what
      // the add/edit screen saves).
      final evening = customer(shift: DeliverySlot.evening);
      await firestoreService.updateCustomer(
          evening, [cow(DeliverySlot.evening)]);
      await planning.refreshCustomer('c1', today: today);

      Future<Map<String, dynamic>?> row(DeliverySlot slot) async => (await db
              .collection('deliveries')
              .doc(DeliveryModel.idFor('c1', today, MilkType.cow, slot))
              .get())
          .data();

      final oldRow = await row(DeliverySlot.morning);
      expect(oldRow!['removed'], true, reason: 'kept, just off the list');
      final newRow = await row(DeliverySlot.evening);
      expect(newRow!['status'], 'pending');
      expect(newRow['quantityLitres'], 1.5);
      expect(newRow['timeSlot'], 'evening');

      final saved = await firestoreService.getCustomer('c1');
      expect(saved!.shift, DeliverySlot.evening);
    });
  });
}
