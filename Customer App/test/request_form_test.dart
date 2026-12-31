import 'package:customer_app/screens/requests_screen.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// The request form: one day / several days / until changed, today included.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService fs;
  final today = DateUtils.dateOnly(DateTime.now());

  setUp(() async {
    db = FakeFirebaseFirestore();
    fs = FirestoreService(firestore: db);
    await db.collection('subscriptions').doc('c1_cow').set(SubscriptionModel(
          id: 'c1_cow',
          customerId: 'c1',
          milkType: MilkType.cow,
          quantityLitres: 1,
          frequency: 'daily',
          startDate: DateTime(2026, 1, 1),
        ).toMap());
  });

  Future<void> open(WidgetTester tester) async {
    // A small phone, so an overflow in the form fails the test.
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: RequestsScreen(customerId: 'c1', firestoreService: fs),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String field, String value) async {
    await tap(tester, find.text(field));
    await tap(tester, find.text(value).last);
  }

  testWidgets('skip today is sent as a pending one-day request',
      (tester) async {
    await open(tester);
    await tap(tester, find.text('New request'));
    await tap(tester, find.text('Today'));
    await tap(tester, find.text('Send request'));
    final r = (await fs.getExceptions('c1')).single;
    expect(r.type, ExceptionType.skip);
    expect(r.date, today);
    expect(r.appliesFrom, ExceptionScope.single);
    expect(r.status, ExceptionStatus.pending);
  });

  testWidgets('today is refused once its milk is delivered', (tester) async {
    final row = DeliveryModel(
        customerId: 'c1',
        date: today,
        milkType: MilkType.cow,
        quantityLitres: 1,
        rateApplied: 60,
        status: DeliveryStatus.delivered);
    await db.collection('deliveries').doc(row.id).set(row.toMap());
    await open(tester);
    await tap(tester, find.text('New request'));
    await tap(tester, find.text('Today'));
    expect(find.textContaining('already done'), findsOneWidget);
    await tap(tester, find.text('Send request'));
    expect(await fs.getExceptions('c1'), isEmpty);
    await tap(tester, find.text('Tomorrow'));
    await tap(tester, find.text('Send request'));
    expect(await fs.getExceptions('c1'), hasLength(1));
  });

  testWidgets('change quantity for several days', (tester) async {
    await open(tester);
    await tap(tester, find.text('New request'));
    await tap(tester, find.text('Change quantity'));
    await choose(tester, 'One day', 'Several days');
    await tap(tester, find.text('Tomorrow'));
    await choose(tester, 'Milk', 'Cow');
    await tap(tester, find.text('Send request'));
    expect(find.text('Choose the last day.'), findsOneWidget);
    await tap(tester, find.text('Pick the last day'));
    await tap(tester, find.text('OK')); // offers the day after the first
    await tap(tester, find.text('Send request'));
    final sent = await fs.getExceptions('c1');
    expect(sent, hasLength(2));
    expect(sent.map((r) => r.groupId).toSet(), hasLength(1));
    expect(sent.every((r) => r.type == ExceptionType.quantityChange), isTrue);
    expect(sent.every((r) => r.requestedQty == 1.0), isTrue);
    expect(find.textContaining('(2 days)'), findsOneWidget);

    // Edit opens the same range again.
    await tap(tester, find.text('Edit'));
    expect(find.text('Several days'), findsOneWidget);
    expect(find.textContaining('Until '), findsOneWidget);
  });

  testWidgets('skip until changed, then start milk again', (tester) async {
    await open(tester);
    await tap(tester, find.text('New request'));
    await choose(tester, 'One day', 'Until I change it');
    await tap(tester, find.text('Tomorrow'));
    await tap(tester, find.text('Send request'));
    expect(find.text('Start milk again'), findsNothing); // not approved yet

    await fs.respondToRequests(
        requests: await fs.getExceptions('c1'),
        approve: true,
        adminUid: 'admin1');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Start milk again'));
    await tap(tester, find.text('OK'));
    final all = await fs.getExceptions('c1');
    expect(all, hasLength(2));
    final resume = all.firstWhere((r) => r.isResume);
    expect(resume.status, ExceptionStatus.pending);
    expect(find.text('Start milk again'), findsNothing); // already asked
    expect(find.text('Edit'), findsNothing);
  });
}
