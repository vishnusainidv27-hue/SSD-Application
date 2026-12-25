import 'package:delivery_boy_app/screens/daily_delivery_list_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// The delivery boy gives a different quantity at the door.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService firestore;
  final today = DateUtils.dateOnly(DateTime.now());

  Future<Map<String, dynamic>> stored() async => (await db
          .collection('deliveries')
          .doc(DeliveryModel.idFor('c1', today, MilkType.buffalo))
          .get())
      .data()!;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    db = FakeFirebaseFirestore();
    firestore = FirestoreService(firestore: db);
    await db.collection('customers').doc('c1').set(CustomerModel(
          id: 'c1',
          name: 'Asha',
          mobile: '9999999999',
          societyName: 'Green Valley',
          blockName: 'A',
          floor: '1',
          flatNumber: '101',
          landmark: '',
          finalAddress: '',
          milkTypes: const [MilkType.buffalo],
          active: true,
          assignedDeliveryBoyId: 'boy1',
        ).toMap());
    final row = DeliveryModel(
      customerId: 'c1',
      date: today,
      milkType: MilkType.buffalo,
      quantityLitres: 2,
      rateApplied: 85,
      status: DeliveryStatus.pending,
      deliveryBoyId: 'boy1',
    );
    await db.collection('deliveries').doc(row.id).set(row.toMap());
    await tester.pumpWidget(MaterialApp(
      home: DailyDeliveryListScreen(
        deliveryBoyId: 'boy1',
        firestoreService: firestore,
        onSignOut: () {},
        planningService: DeliveryPlanningService(
            firestoreService: firestore,
            pricingService: PricingService(firestore: db),
            firestore: db),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> give(WidgetTester tester, String litres) async {
    await tester.enterText(find.byType(TextFormField), litres);
    await tester.tap(find.text('Mark delivered'));
    await tester.pumpAndSettle();
  }

  testWidgets('2 L planned, 1 L given, then undo brings 2 L back',
      (tester) async {
    await open(tester);
    await tester.tap(find.text('Delivered, different quantity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 L'));
    await tester.tap(find.text('Mark delivered'));
    await tester.pumpAndSettle();

    var d = await stored();
    expect(d['status'], 'delivered');
    expect(d['quantityLitres'], 1);
    expect(d['plannedLitres'], 2);
    expect(find.text('Quantity changed at delivery: 2 L → 1 L'), findsOneWidget);

    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo: not marked yet'));
    await tester.pumpAndSettle();
    d = await stored();
    expect(d['status'], 'pending');
    expect(d['quantityLitres'], 2);
    expect(d['remark'], isNull);
    expect(d.containsKey('plannedLitres'), isFalse);
  });

  testWidgets('0 and typing mistakes are refused, cancel changes nothing',
      (tester) async {
    await open(tester);
    await tester.tap(find.text('Delivered, different quantity'));
    await tester.pumpAndSettle();
    await give(tester, '0');
    expect(find.text('No milk given? Use "Not delivered"'), findsOneWidget);
    await give(tester, '150');
    expect(find.text('Too much. Check the quantity'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await stored())['status'], 'pending');
  });

  testWidgets('a wrong plain Delivered can be corrected to 1.5 L',
      (tester) async {
    await open(tester);
    await tester.tap(find.text('Delivered'));
    await tester.pumpAndSettle();
    expect((await stored())['quantityLitres'], 2);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delivered, different quantity'));
    await tester.pumpAndSettle();
    await give(tester, '1,5');
    final d = await stored();
    expect(d['quantityLitres'], 1.5);
    expect(d['plannedLitres'], 2);
  });
}
