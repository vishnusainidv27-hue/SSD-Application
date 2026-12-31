import 'package:admin_mobile_app/screens/request_history_view.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

class _Auth extends AuthService {
  @override
  String? get currentUserId => 'admin1';
}

/// Approval queue → History: pick a day, filter by status, modify.
void main() {
  late FirestoreService fs;
  final today = DateUtils.dateOnly(DateTime.now());

  Future<void> open(WidgetTester tester) async {
    final db = FakeFirebaseFirestore();
    fs = FirestoreService(firestore: db);
    await db.collection('customers').doc('c1').set({'name': 'Asha'});
    await db.collection('customers').doc('c2').set({'name': 'Ravi'});
    DeliveryExceptionModel request(String customer, double? qty) =>
        DeliveryExceptionModel(
          customerId: customer,
          date: today,
          type: qty == null ? ExceptionType.skip : ExceptionType.quantityChange,
          milkType: MilkType.cow,
          requestedQty: qty,
          status: ExceptionStatus.pending,
        );
    await fs.submitRequests([request('c1', 2)]);
    await fs.respondToRequests(
        requests: await fs.getExceptions('c1'),
        approve: true,
        adminUid: 'admin1');
    await fs.submitRequests([request('c2', null)]);

    // A small phone, so an overflow fails the test.
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: RequestHistoryView(
          authService: _Auth(),
          firestoreService: fs,
          planningService: DeliveryPlanningService(
              firestoreService: fs,
              pricingService: PricingService(firestore: db),
              firestore: db),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('status filter and day', (tester) async {
    await open(tester);
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Ravi'), findsOneWidget);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Approved'));
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Ravi'), findsNothing);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Pending'));
    expect(find.text('Asha'), findsNothing);
    expect(find.text('Ravi'), findsOneWidget);
    await tap(tester, find.byTooltip('Previous day'));
    expect(find.text('No pending requests for this day.'), findsOneWidget);
    await tap(tester, find.byTooltip('Next day'));
    await tap(tester, find.text('Asked / answered'));
    expect(find.text('Ravi'), findsOneWidget);
  });

  testWidgets('change the quantity, then cancel an approval', (tester) async {
    await open(tester);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Approved'));
    await tap(tester, find.text('Change quantity'));
    await tester.enterText(find.byType(TextFormField), '3');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect((await fs.getExceptions('c1')).single.requestedQty, 3);
    expect(find.textContaining('3.0 L'), findsOneWidget);

    await tap(tester, find.text('Cancel approval'));
    await tester.enterText(find.byType(TextField), 'By mistake');
    await tap(tester, find.widgetWithText(FilledButton, 'Cancel approval'));
    final e = (await fs.getExceptions('c1')).single;
    expect(e.status, ExceptionStatus.rejected);
    expect(e.note, 'By mistake');
    expect(find.text('Asha'), findsNothing); // no longer approved
  });
}
