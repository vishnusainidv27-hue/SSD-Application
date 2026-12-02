import 'package:flutter_test/flutter_test.dart';
import 'package:ssd_shared/ssd_shared.dart';

void main() {
  final day = DateTime(2026, 9, 25);

  SubscriptionModel line(MilkType type, String timeSlot, double qty) =>
      SubscriptionModel(
        id: SubscriptionModel.idFor('c1', type, DeliverySlot.fromName(timeSlot)),
        customerId: 'c1',
        milkType: type,
        quantityLitres: qty,
        frequency: 'daily',
        startDate: DateTime(2026, 1, 1),
        timeSlot: timeSlot,
      );

  // Cow 1 L morning, buffalo 0.5 L evening.
  final subs = [
    line(MilkType.cow, 'morning', 1),
    line(MilkType.buffalo, 'evening', 0.5),
  ];

  DeliveryExceptionModel skip({MilkType? milk, DeliverySlot? slot}) =>
      DeliveryExceptionModel(
        customerId: 'c1',
        date: day,
        type: ExceptionType.skip,
        milkType: milk,
        slot: slot,
        status: ExceptionStatus.approved,
      );

  DeliveryExceptionModel change(MilkType milk, double qty,
          {DeliverySlot? slot}) =>
      DeliveryExceptionModel(
        customerId: 'c1',
        date: day,
        type: ExceptionType.quantityChange,
        milkType: milk,
        slot: slot,
        requestedQty: qty,
        status: ExceptionStatus.approved,
      );

  List<(MilkType, DeliverySlot, bool, double)> plan(
          List<DeliveryExceptionModel> ex) =>
      [
        for (final p in plannedDeliveriesForDate(
            subscriptions: subs, exceptions: ex, date: day))
          (p.milkType, p.slot, p.skipped, p.quantityLitres),
      ];

  test('a skip for one milk in one slot skips only that line', () {
    expect(plan([skip(milk: MilkType.cow, slot: DeliverySlot.morning)]), [
      (MilkType.cow, DeliverySlot.morning, true, 1.0),
      (MilkType.buffalo, DeliverySlot.evening, false, 0.5),
    ]);
  });

  test('a skip for a milk type in both slots skips that milk everywhere', () {
    final withBuffaloBothSlots = [
      line(MilkType.cow, 'morning', 1),
      line(MilkType.buffalo, 'evening', 0.5),
    ];
    final result = plannedDeliveriesForDate(
      subscriptions: withBuffaloBothSlots,
      exceptions: [skip(milk: MilkType.buffalo)],
      date: day,
    );
    expect(result.map((p) => p.skipped), [false, true]);
  });

  test('a quantity change applies only to its own milk line and slot', () {
    expect(
        plan([change(MilkType.buffalo, 2, slot: DeliverySlot.evening)]), [
      (MilkType.cow, DeliverySlot.morning, false, 1.0),
      (MilkType.buffalo, DeliverySlot.evening, false, 2.0),
    ]);
  });

  test('a quantity change for a milk type with no slot applies to its lines', () {
    expect(plan([change(MilkType.cow, 1.5)]), [
      (MilkType.cow, DeliverySlot.morning, false, 1.5),
      (MilkType.buffalo, DeliverySlot.evening, false, 0.5),
    ]);
  });

  test('a skip with no milk and no slot still skips the whole day (Admin)', () {
    expect(plan([skip()]), [
      (MilkType.cow, DeliverySlot.morning, true, 1.0),
      (MilkType.buffalo, DeliverySlot.evening, true, 0.5),
    ]);
  });

  test('exception ids include the slot when there is one, and not otherwise', () {
    expect(
        DeliveryExceptionModel.idFor(
            'c1', day, MilkType.cow, ExceptionType.skip),
        'c1_20260925_skip_cow');
    expect(
        DeliveryExceptionModel.idFor(
            'c1', day, MilkType.cow, ExceptionType.skip, DeliverySlot.evening),
        'c1_20260925_skip_cow_evening');
  });

  test('slot is written to Firestore, and no slot means both slots', () {
    final m = skip(milk: MilkType.cow, slot: DeliverySlot.evening).toMap();
    expect(m['slot'], 'evening');
    expect(skip().toMap()['slot'], isNull);
  });
}
