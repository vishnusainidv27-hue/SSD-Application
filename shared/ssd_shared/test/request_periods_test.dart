import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Skip and quantity requests for one day, a range or until changed, and which
/// one applies when several cover the same day (the newest request wins).
void main() {
  DateTime jan(int d) => DateTime(2027, 1, d);

  final cow = SubscriptionModel(
    id: 'c1_cow',
    customerId: 'c1',
    milkType: MilkType.cow,
    quantityLitres: 1,
    frequency: 'daily',
    startDate: DateTime(2026, 1, 1),
  );

  var asked = 0; // each request is made a minute after the one before
  setUp(() => asked = 0);

  /// A request for [from]..[to], or from [from] onward when [onward].
  /// Quantity null = skip.
  List<DeliveryExceptionModel> ask(int from,
      {int? to,
      double? qty,
      bool onward = false,
      bool resume = false,
      MilkType? milk = MilkType.cow}) {
    final createdAt = DateTime(2026, 12, 31, 9, asked++);
    return [
      for (var d = from; d <= (to ?? from); d++)
        DeliveryExceptionModel(
          id: 'r$asked-$d',
          customerId: 'c1',
          date: jan(d),
          type: qty == null && !resume
              ? ExceptionType.skip
              : ExceptionType.quantityChange,
          milkType: milk,
          requestedQty: qty,
          appliesFrom: onward ? ExceptionScope.onward : ExceptionScope.single,
          createdAt: createdAt,
        ),
    ];
  }

  /// Litres on [day]; 0 = skipped.
  double litres(List<DeliveryExceptionModel> e, int day) {
    final p = plannedDeliveriesForDate(
            subscriptions: [cow], exceptions: e, date: jan(day))
        .single;
    return p.skipped ? 0 : p.quantityLitres;
  }

  List<double> days(List<DeliveryExceptionModel> e, List<int> on) =>
      [for (final d in on) litres(e, d)];

  test('a quantity range applies on its days, then the usual comes back', () {
    expect(days(ask(5, to: 14, qty: 2), [4, 5, 10, 14, 15]), [1, 2, 2, 2, 1]);
  });

  test('after a range, an earlier "until changed" quantity comes back', () {
    final e = [...ask(1, qty: 3, onward: true), ...ask(5, to: 7, qty: 2)];
    expect(days(e, [4, 5, 7, 8]), [3, 2, 2, 3]);
  });

  test('a newer "until changed" replaces the rest of an older range', () {
    final e = [...ask(5, to: 14, qty: 2), ...ask(8, qty: 1.5, onward: true)];
    expect(days(e, [5, 7, 8, 9, 14, 15]), [2, 2, 1.5, 1.5, 1.5, 1.5]);
  });

  test('the newest wins whatever order the records are read in', () {
    final e = [...ask(5, to: 14, qty: 2), ...ask(8, qty: 1.5, onward: true)];
    expect(litres(e.reversed.toList(), 9), 1.5);
  });

  test('a skip until changed skips every day from its first day', () {
    expect(days(ask(5, onward: true), [4, 5, 31]), [1, 0, 0]);
  });

  test('"start milk again" ends it and keeps the earlier quantity', () {
    final e = [
      ...ask(1, qty: 3, onward: true),
      ...ask(5, onward: true),
      ...ask(10, resume: true, onward: true),
    ];
    expect(days(e, [4, 5, 9, 10, 20]), [3, 0, 0, 3, 3]);
  });

  test('a skip asked for after starting again still counts', () {
    final e = [
      ...ask(5, onward: true),
      ...ask(10, resume: true, onward: true),
      ...ask(15, onward: true),
    ];
    expect(days(e, [9, 10, 14, 15, 20]), [0, 1, 1, 0, 0]);
  });

  test('a newer one-day quantity delivers that day of an open-ended skip', () {
    final e = [...ask(5, onward: true), ...ask(8, qty: 2)];
    expect(days(e, [7, 8, 9]), [0, 2, 0]);
  });

  test('a newer "until changed" quantity never cancels a booked range skip',
      () {
    final e = [...ask(5, to: 8), ...ask(3, qty: 2, onward: true)];
    expect(days(e, [3, 5, 8, 9]), [2, 0, 0, 2]);
    final midway = [...ask(5, to: 8), ...ask(6, qty: 2, onward: true)];
    expect(days(midway, [5, 6, 8, 9]), [0, 0, 0, 2]);
  });

  test('a quantity from before an open-ended skip starts does not end it', () {
    final e = [...ask(10, onward: true), ...ask(5, qty: 2, onward: true)];
    expect(days(e, [5, 9, 10, 20]), [2, 2, 0, 0]);
  });

  test('a newer skip beats an older quantity change', () {
    final e = [...ask(5, to: 9, qty: 2), ...ask(7)];
    expect(days(e, [6, 7, 8]), [2, 0, 2]);
  });

  test('isReplacedBy: ended by starting again, not by a cow-only change', () {
    final skip = ask(5, onward: true, milk: null).single;
    final cowOnly = ask(6, qty: 2, onward: true).single;
    final resume = ask(10, resume: true, onward: true, milk: null).single;
    expect(isReplacedBy(skip, [skip, cowOnly], jan(20)), isFalse);
    expect(isReplacedBy(skip, [skip, resume], jan(9)), isFalse);
    expect(isReplacedBy(skip, [skip, resume], jan(10)), isTrue);
  });

  test('markedDeliveries finds only delivered / not delivered entries', () {
    DeliveryModel row(DeliverySlot slot, DeliveryStatus status) =>
        DeliveryModel(
            customerId: 'c1',
            date: jan(5),
            milkType: MilkType.cow,
            quantityLitres: 1,
            rateApplied: 60,
            status: status,
            timeSlot: slot);
    final rows = [
      row(DeliverySlot.morning, DeliveryStatus.delivered),
      row(DeliverySlot.evening, DeliveryStatus.pending),
    ];
    expect(markedDeliveries(rows, day: jan(5)), hasLength(1));
    expect(markedDeliveries(rows, day: jan(5), slot: DeliverySlot.evening),
        isEmpty);
    expect(markedDeliveries(rows, day: jan(6)), isEmpty);
  });

  group('saved and answered', () {
    late FakeFirebaseFirestore db;
    late FirestoreService fs;
    setUp(() {
      db = FakeFirebaseFirestore();
      fs = FirestoreService(firestore: db);
    });

    Future<String> messageFor(List<DeliveryExceptionModel> sent) async {
      await fs.submitRequests([
        for (final r in sent)
          DeliveryExceptionModel(
            customerId: r.customerId,
            date: r.date,
            type: r.type,
            milkType: r.milkType,
            requestedQty: r.requestedQty,
            appliesFrom: r.appliesFrom,
            status: ExceptionStatus.pending,
          ),
      ]);
      await fs.respondToRequests(
          requests: await fs.getExceptions('c1'),
          approve: true,
          adminUid: 'admin1');
      final notes = await db.collection('notifications').get();
      return notes.docs.single.data()['message'] as String;
    }

    test('a quantity range is one group, one answer, worded as quantity',
        () async {
      final message = await messageFor(ask(5, to: 7, qty: 2));
      expect(
          message,
          'Admin approved your quantity-change request '
          'from 2027-01-05 to 2027-01-07 (3 days).');
      final saved = await fs.getExceptions('c1');
      expect(groupRequests(saved), hasLength(1));
      expect(days(saved, [4, 5, 7, 8]), [1, 2, 2, 1]);
    });

    test('an open-ended skip keeps its scope when saved', () async {
      final message = await messageFor(ask(5, onward: true));
      expect(
          message,
          'Admin approved your request to skip delivery '
          'from 2027-01-05 until you change it.');
      expect((await fs.getExceptions('c1')).single.appliesFrom,
          ExceptionScope.onward);
    });

    test('"start milk again" has its own wording', () async {
      expect(await messageFor(ask(5, resume: true, onward: true)),
          'Admin approved your request to start milk again from 2027-01-05.');
      expect((await fs.getExceptions('c1')).single.isResume, isTrue);
    });
  });

  test('request text', () {
    expect(
        describeRequest(ask(5, qty: 0.5).single), 'Cow · both slots: 500 ml');
    expect(describeRequest(ask(5, milk: null).single),
        'Skip all milk · both slots');
    expect(requestDates(ask(5, onward: true)),
        'From Tue, 05-Jan-2027 until changed');
    expect(requestDates(ask(5, resume: true, onward: true)),
        'From Tue, 05-Jan-2027');
    expect(
        requestDates(ask(5, to: 7)), 'Tue 05-Jan to Thu, 07-Jan-2027 (3 days)');
  });
}
