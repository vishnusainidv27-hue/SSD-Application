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
          reason:
              'the Firestore rules compare shift; writing it is Admin-only');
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
      await firestoreService
          .createCustomer(morning, [cow(DeliverySlot.morning)]);
      await planning.generateDeliveries(
          from: today, to: today, customer: morning, today: today);

      // Admin switches the shift to Evening: the line moves with it (what
      // the add/edit screen saves).
      final evening = customer(shift: DeliverySlot.evening);
      await firestoreService
          .updateCustomer(evening, [cow(DeliverySlot.evening)]);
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

  group('shift change requests (customer asks, Admin approves)', () {
    late FakeFirebaseFirestore db;
    late FirestoreService service;

    SubscriptionModel line(MilkType t, DeliverySlot slot, double qty) =>
        SubscriptionModel(
          id: SubscriptionModel.idFor('c1', t, slot),
          customerId: 'c1',
          milkType: t,
          grade: 'Premium',
          quantityLitres: qty,
          frequency: 'daily',
          startDate: DateTime(2026, 1, 1),
          timeSlot: slot.name,
        );

    setUp(() async {
      db = FakeFirebaseFirestore();
      service = FirestoreService(firestore: db);
      await db
          .collection('users')
          .doc('c1')
          .set({'name': 'Asha', 'role': 'customer', 'active': true});
      await service.createCustomer(
          customer(), [line(MilkType.cow, DeliverySlot.morning, 1.5)]);
    });

    Future<ShiftRequestModel> onlyPending() async =>
        (await service.watchPendingShiftRequests().first).single;

    test('a request is pending and the shift does not change yet', () async {
      final sent = await service.submitShiftRequest(
          customerId: 'c1',
          fromShift: DeliverySlot.morning,
          toShift: DeliverySlot.evening);
      expect(sent, isTrue);

      final req = await onlyPending();
      expect(req.toShift, DeliverySlot.evening);
      expect((await service.getCustomer('c1'))!.shift, DeliverySlot.morning);
      expect((await service.getSubscriptions('c1')).single.slot,
          DeliverySlot.morning);
    });

    test('a second request while one is pending is refused', () async {
      await service.submitShiftRequest(
          customerId: 'c1',
          fromShift: DeliverySlot.morning,
          toShift: DeliverySlot.evening);
      final again = await service.submitShiftRequest(
          customerId: 'c1',
          fromShift: DeliverySlot.morning,
          toShift: DeliverySlot.evening);
      expect(again, isFalse);
      expect((await service.watchShiftRequests('c1').first).length, 1);
    });

    test('asking for the shift you already have is refused', () async {
      expect(
          await service.submitShiftRequest(
              customerId: 'c1',
              fromShift: DeliverySlot.morning,
              toShift: DeliverySlot.morning),
          isFalse);
    });

    test('approving sets the shift, moves the line and notifies', () async {
      await service.submitShiftRequest(
          customerId: 'c1',
          fromShift: DeliverySlot.morning,
          toShift: DeliverySlot.evening);
      await service.respondToShiftRequest(
          request: await onlyPending(), approve: true, adminUid: 'admin1');

      expect((await service.getCustomer('c1'))!.shift, DeliverySlot.evening);
      final subs = await service.getSubscriptions('c1');
      expect(subs.single.slot, DeliverySlot.evening);
      expect(subs.single.id, 'c1_cow_evening');
      expect(subs.single.quantityLitres, 1.5, reason: 'quantity kept');
      expect(subs.single.grade, 'Premium', reason: 'grade kept');
      expect((await service.watchShiftRequests('c1').first).single.status,
          ShiftRequestStatus.approved);
      final notes = await service.watchNotifications('c1').first;
      expect(notes.single.message, contains('Evening'));
    });

    test('rejecting changes nothing on the customer, but notifies', () async {
      await service.submitShiftRequest(
          customerId: 'c1',
          fromShift: DeliverySlot.morning,
          toShift: DeliverySlot.evening);
      await service.respondToShiftRequest(
          request: await onlyPending(),
          approve: false,
          adminUid: 'admin1',
          note: 'Evening route is full');

      expect((await service.getCustomer('c1'))!.shift, DeliverySlot.morning);
      expect((await service.getSubscriptions('c1')).single.slot,
          DeliverySlot.morning);
      final req = (await service.watchShiftRequests('c1').first).single;
      expect(req.status, ShiftRequestStatus.rejected);
      expect(req.note, 'Evening route is full');
      expect((await service.watchNotifications('c1').first).single.message,
          contains('Evening route is full'));
      // And they may ask again afterwards.
      expect(
          await service.submitShiftRequest(
              customerId: 'c1',
              fromShift: DeliverySlot.morning,
              toShift: DeliverySlot.evening),
          isTrue);
    });

    test('a milk already taken in the new shift is not merged away', () async {
      // Cow both morning and evening, buffalo morning only.
      await service.updateCustomer(customer(), [
        line(MilkType.cow, DeliverySlot.morning, 1),
        line(MilkType.cow, DeliverySlot.evening, 2),
        line(MilkType.buffalo, DeliverySlot.morning, 0.5),
      ]);
      await service.submitShiftRequest(
          customerId: 'c1',
          fromShift: DeliverySlot.morning,
          toShift: DeliverySlot.evening);
      await service.respondToShiftRequest(
          request: await onlyPending(), approve: true, adminUid: 'admin1');

      final subs = {
        for (final s in await service.getSubscriptions('c1')) s.id: s
      };
      expect(subs.keys.toSet(),
          {'c1_cow', 'c1_cow_evening', 'c1_buffalo_evening'});
      expect(subs['c1_cow']!.quantityLitres, 1, reason: 'kept, not merged');
      expect(subs['c1_cow_evening']!.quantityLitres, 2);
    });
  });
}
