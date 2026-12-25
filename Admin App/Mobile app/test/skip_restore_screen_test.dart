import 'package:admin_mobile_app/screens/customer_day_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Admin's day screen: a skipped entry changed back gets its quantity back.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService firestore;
  final day = DateUtils.dateOnly(DateTime.now());

  final customer = CustomerModel(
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
    active: true,
    assignedDeliveryBoyId: 'boy1',
  );

  Future<DeliveryModel> stored([MilkType milk = MilkType.cow]) async =>
      DeliveryModel.fromFirestore(await db
          .collection('deliveries')
          .doc(DeliveryModel.idFor('c1', day, milk))
          .get());

  Future<void> open(WidgetTester tester, DeliveryModel row) async {
    db = FakeFirebaseFirestore();
    firestore = FirestoreService(firestore: db);
    final pricing = PricingService(firestore: db);
    await db.collection('customers').doc('c1').set(customer.toMap());
    await firestore.saveDelivery(row);
    await tester.pumpWidget(MaterialApp(
      // The test font's letters are full-width squares, about twice as wide
      // as Roboto, so the menu labels would overflow at normal size.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(0.5)),
        child: child!,
      ),
      home: CustomerDayScreen(
        customer: customer,
        date: day,
        authService: AuthService(),
        firestoreService: firestore,
        pricingService: pricing,
        planningService: DeliveryPlanningService(
            firestoreService: firestore,
            pricingService: pricing,
            firestore: db),
      ),
    ));
    await tester.pumpAndSettle();
  }

  DeliveryModel row(DeliveryStatus status, double qty) => DeliveryModel(
        customerId: 'c1',
        date: day,
        milkType: MilkType.cow,
        quantityLitres: qty,
        rateApplied: 60,
        status: status,
        deliveryBoyId: 'boy1',
      );

  Future<void> choose(WidgetTester tester, String action) async {
    await tester.tap(find.byType(PopupMenuButton<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  testWidgets('skip, then delivered: 2 L comes back', (tester) async {
    await open(tester, row(DeliveryStatus.pending, 2));
    await choose(tester, 'Skip this line');
    expect((await stored()).status, DeliveryStatus.skipped);
    expect((await stored()).quantityLitres, 0);

    await choose(tester, 'Mark delivered');
    expect((await stored()).status, DeliveryStatus.delivered);
    expect((await stored()).quantityLitres, 2);
    expect(find.textContaining('amount ₹120.00'), findsOneWidget);
  });

  testWidgets('skip, then not delivered, then pending: 2 L is kept',
      (tester) async {
    await open(tester, row(DeliveryStatus.pending, 2));
    await choose(tester, 'Skip this line');
    await choose(tester, 'Mark not delivered…');
    await tester.tap(find.text('Gate locked'));
    await tester.pumpAndSettle();
    expect((await stored()).status, DeliveryStatus.notDelivered);
    expect((await stored()).quantityLitres, 2);

    await choose(tester, 'Skip this line');
    await choose(tester, 'Set to pending');
    expect((await stored()).status, DeliveryStatus.pending);
    expect((await stored()).quantityLitres, 2);
  });

  testWidgets('skip, change milk, then delivered: 2 L of the new milk',
      (tester) async {
    await open(tester, row(DeliveryStatus.pending, 2));
    await choose(tester, 'Skip this line');
    await choose(tester, 'Change milk to Buffalo…');
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect((await stored(MilkType.buffalo)).status, DeliveryStatus.skipped);
    expect((await stored(MilkType.buffalo)).quantityLitres, 0);

    await choose(tester, 'Mark delivered');
    expect((await stored(MilkType.buffalo)).quantityLitres, 2);
  });

  testWidgets('no quantity known: Admin is asked, cancel changes nothing',
      (tester) async {
    await open(tester, row(DeliveryStatus.skipped, 0));
    await choose(tester, 'Mark delivered');
    expect(find.text('Quantity (litres)'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await stored()).status, DeliveryStatus.skipped);

    await choose(tester, 'Mark delivered');
    await tester.enterText(find.byType(TextFormField), '1.5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    if (find.text('Quantity (litres)').evaluate().isNotEmpty) {
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();
    }
    expect((await stored()).status, DeliveryStatus.delivered);
    expect((await stored()).quantityLitres, 1.5);
  });

  testWidgets('2 L planned, 1 L given at the door: undone by Admin, 2 L again',
      (tester) async {
    DeliveryModel given() => row(DeliveryStatus.pending, 2).markedByDeliveryBoy(
        DeliveryStatus.delivered,
        deliveryBoyId: 'boy1',
        givenLitres: 1);
    await open(tester, given());
    expect(find.textContaining('2 L → 1 L'), findsOneWidget);
    expect(find.textContaining('amount ₹60.00'), findsOneWidget);
    await choose(tester, 'Set to pending');
    expect((await stored()).quantityLitres, 2);
    expect((await stored()).plannedLitres, isNull);

    await firestore.markDelivery(given());
    await tester.pumpAndSettle();
    await choose(tester, 'Mark not delivered…');
    await tester.tap(find.text('Gate locked'));
    await tester.pumpAndSettle();
    expect((await stored()).quantityLitres, 2);

    await firestore.markDelivery(given());
    await tester.pumpAndSettle();
    await choose(tester, 'Skip this line');
    expect((await stored()).quantityLitres, 0);
    expect((await stored()).quantityBeforeSkip, 2);
  });
}
