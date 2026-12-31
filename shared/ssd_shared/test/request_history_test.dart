import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Admin's request history by day, and modifying an answered request.
void main() {
  late FakeFirebaseFirestore db;
  late FirestoreService fs;
  DateTime jan(int d) => DateTime(2027, 1, d);
  final today = jan(5);

  setUp(() {
    db = FakeFirebaseFirestore();
    fs = FirestoreService(firestore: db);
  });

  final cow = SubscriptionModel(
    id: 'c1_cow',
    customerId: 'c1',
    milkType: MilkType.cow,
    quantityLitres: 1,
    frequency: 'daily',
    startDate: DateTime(2026, 1, 1),
  );

  Future<void> save(int from,
      {int? to,
      double? qty,
      bool onward = false,
      ExceptionStatus status = ExceptionStatus.approved,
      String customer = 'c1',
      DateTime? asked,
      DateTime? answered}) async {
    final group = to == null ? null : 'g$from-$to';
    for (var d = from; d <= (to ?? from); d++) {
      final e = DeliveryExceptionModel(
        id: 'x',
        customerId: customer,
        date: jan(d),
        type: qty == null ? ExceptionType.skip : ExceptionType.quantityChange,
        milkType: MilkType.cow,
        requestedQty: qty,
        appliesFrom: onward ? ExceptionScope.onward : ExceptionScope.single,
        status: status,
        groupId: group,
      );
      await db.collection('deliveryExceptions').add({
        ...e.toMap(),
        'createdAt': Timestamp.fromDate(asked ?? DateTime(2026, 12, 30, 9)),
        if (answered != null) 'answeredAt': Timestamp.fromDate(answered),
      });
    }
  }

  Future<List<double>> litres(List<int> on) async {
    final e = await fs.getExceptions('c1');
    return [
      for (final d in on)
        () {
          final p = plannedDeliveriesForDate(
                  subscriptions: [cow], exceptions: e, date: jan(d))
              .single;
          return p.skipped ? 0.0 : p.quantityLitres;
        }()
    ];
  }

  Future<String> message() async =>
      (await db.collection('notifications').get()).docs.last.data()['message']
          as String;

  group('history', () {
    test('a delivery day lists every status, with whole ranges', () async {
      await save(4, to: 7, qty: 2);
      await save(5, status: ExceptionStatus.pending, customer: 'c2');
      await save(5, status: ExceptionStatus.rejected, customer: 'c3');
      await save(9, customer: 'c4');
      final found = await fs.getRequestsForDay(jan(5));
      expect(found, hasLength(3));
      expect(found.firstWhere((g) => g.length > 1), hasLength(4));
      expect(await fs.getRequestsForDay(jan(20)), isEmpty);
    });

    test('an open-ended request shows on every day it runs', () async {
      await save(3, onward: true);
      expect(await fs.getRequestsForDay(jan(2)), isEmpty);
      expect(await fs.getRequestsForDay(jan(3)), hasLength(1));
      expect(await fs.getRequestsForDay(jan(25)), hasLength(1));
    });

    test('by the day it was asked or answered', () async {
      await save(20,
          asked: DateTime(2027, 1, 2, 23, 59), answered: DateTime(2027, 1, 4));
      Future<int> on(int d) async =>
          (await fs.getRequestsHandledOn(jan(d))).length;
      expect([await on(1), await on(2), await on(3), await on(4), await on(5)],
          [0, 1, 0, 1, 0]);
    });

    test('answering records when', () async {
      await save(20, status: ExceptionStatus.pending);
      await fs.respondToRequests(
          requests: await fs.getExceptions('c1'),
          approve: true,
          adminUid: 'a1');
      expect((await fs.getExceptions('c1')).single.answeredAt, isNotNull);
      expect(await fs.getRequestsHandledOn(DateTime.now()), hasLength(1));
    });
  });

  group('modify', () {
    Future<void> cancel() async => fs.cancelApprovedRequests(
        group: groupRequests(await fs.getExceptions('c1')).first,
        adminUid: 'a1',
        today: today);

    test('cancelling a skip range keeps the days gone by skipped', () async {
      await save(3, to: 8);
      await cancel();
      expect(await litres([3, 4, 5, 8]), [0, 0, 1, 1]);
      final groups = groupRequests(await fs.getExceptions('c1'));
      expect({for (final g in groups) g.first.status: g.length},
          {ExceptionStatus.approved: 2, ExceptionStatus.rejected: 4});
      expect(await message(), contains('from 2027-01-05 to 2027-01-08'));
    });

    test('cancelling a running open-ended skip stops it from today', () async {
      await save(2, onward: true);
      await cancel();
      expect(await litres([1, 2, 4, 5, 20]), [1, 0, 0, 1, 1]);
      final e = (await fs.getExceptions('c1')).single;
      expect(e.status, ExceptionStatus.approved);
      expect(requestDates([e]), 'Sat 02-Jan to Mon, 04-Jan-2027 (stopped)');
      expect(await fs.getRequestsForDay(jan(10)), isEmpty);
      expect(await fs.getRequestsForDay(jan(4)), hasLength(1));
    });

    test('a quantity change on a running one keeps past litres', () async {
      await save(2, qty: 2, onward: true);
      await fs.changeApprovedQuantity(
          group: await fs.getExceptions('c1'),
          litres: 3,
          adminUid: 'a1',
          today: today);
      expect(await litres([1, 2, 4, 5, 20]), [1, 2, 2, 3, 3]);
    });

    test('a modified request still loses to a newer one', () async {
      await save(2, qty: 2, onward: true);
      await save(10, qty: 4, onward: true, asked: DateTime(2026, 12, 31));
      final first =
          (await fs.getExceptions('c1')).firstWhere((e) => e.date == jan(2));
      await fs.changeApprovedQuantity(
          group: [first], litres: 3, adminUid: 'a1', today: today);
      expect(await litres([5, 9, 10, 20]), [3, 3, 4, 4]);
    });

    test('a quantity change on a range changes today and later only', () async {
      await save(3, to: 8, qty: 2);
      await fs.changeApprovedQuantity(
          group: groupRequests(await fs.getExceptions('c1')).single,
          litres: 0.5,
          adminUid: 'a1',
          today: today);
      expect(await litres([3, 4, 5, 8, 9]), [2, 2, 0.5, 0.5, 1]);
      expect(await message(), endsWith('to 500 ml.'));
    });

    test('a request entirely in the past can be corrected', () async {
      await save(2, to: 3);
      await cancel();
      expect(await litres([2, 3]), [1, 1]);
    });

    test('approving a rejected open-ended skip starts today', () async {
      await save(2, onward: true, status: ExceptionStatus.rejected);
      await fs.approveRejectedRequests(
          group: await fs.getExceptions('c1'), adminUid: 'a1', today: today);
      expect(await litres([2, 4, 5, 20]), [1, 1, 0, 0]);
    });

    test('a change Admin made directly is removed', () async {
      await fs.saveExceptions([
        DeliveryExceptionModel(
            customerId: 'c1', date: jan(9), type: ExceptionType.skip),
      ]);
      expect((await fs.getExceptions('c1')).single.isAdminMade, isTrue);
      await cancel();
      expect(await fs.getExceptions('c1'), isEmpty);
    });
  });
}
