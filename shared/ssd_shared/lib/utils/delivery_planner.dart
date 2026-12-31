import '../models/delivery_exception_model.dart';
import '../models/delivery_model.dart';
import '../models/delivery_slot.dart';
import '../models/price_model.dart';
import '../models/subscription_model.dart';

/// What a customer is scheduled to get for one milk type on one day, after
/// applying any in-effect exception for that date (Requirements §5.2: "Today's
/// /tomorrow's scheduled delivery").
///
/// Pure and Firestore-free, so it works the same on the dashboard today and
/// inside the Phase 6 delivery-list generator later.
class PlannedDelivery {
  const PlannedDelivery({
    required this.milkType,
    required this.grade,
    required this.quantityLitres,
    required this.skipped,
    this.slot = DeliverySlot.morning,
  });

  final MilkType milkType;

  /// Morning or evening, from the subscription's slot.
  final DeliverySlot slot;

  /// The subscription's price grade (see [PriceModel.grade]) — carried
  /// through so [DeliveryPlanningService] prices this delivery at the right
  /// rate. Admin-only concept; never shown in customer-facing UI.
  final String grade;

  /// The quantity that would be delivered if not skipped (already reflects
  /// any quantity-change exception for the day).
  final double quantityLitres;
  final bool skipped;
}

/// What [subscriptions] (as of [date]) would be delivered on [date], with
/// [exceptions] applied. Callers may pass exceptions of any status — only
/// `approved` ones affect the plan (Requirements §5.5: "the old/default
/// quantity remains in effect until approved"); `pending`/`rejected` ones are
/// ignored here.
///
/// A `single`-scope exception applies only on its own date; an `onward` one
/// applies from its date forward. When several cover the same milk line and
/// day, **the most recently requested one wins** (user decision, 31 Dec 2026),
/// whatever its scope or start date. So "1 L until I change it" from the 8th
/// also replaces the rest of an older 5th-14th change.
///
/// Skips are protected from being undone by accident. A newer quantity change
/// brings milk back on a skipped day only when it is meant for that day: a
/// one-day/range change on that date, or, for an open-ended skip, an onward
/// change starting on or after the skip's first day. An open-ended quantity
/// change never cancels a one-day/range skip (a booked holiday).
List<PlannedDelivery> plannedDeliveriesForDate({
  required List<SubscriptionModel> subscriptions,
  required List<DeliveryExceptionModel> exceptions,
  required DateTime date,
}) {
  final day = PriceModel.dateOnly(date);
  final inEffect = [
    for (final e in exceptions)
      if (e.status == ExceptionStatus.approved && _covers(e, day)) e,
  ];

  // "Most recent wins": order candidates so the one that should apply ends up
  // last, then simply overwrite as we go.
  final ranked = [...inEffect]..sort(_byRecency);

  return [
    for (final sub in subscriptions)
      if (sub.active && !day.isBefore(PriceModel.dateOnly(sub.startDate)))
        _planLine(sub, ranked),
  ];
}

/// One milk line's day. An exception applies to the line when its milk type is
/// null or matches, and its slot is null or matches.
PlannedDelivery _planLine(
    SubscriptionModel sub, List<DeliveryExceptionModel> ranked) {
  final skips = <DeliveryExceptionModel>[];
  final changes = <DeliveryExceptionModel>[];
  var quantity = sub.quantityLitres;
  for (final e in ranked) {
    if ((e.milkType != null && e.milkType != sub.milkType) ||
        (e.slot != null && e.slot != sub.slot)) {
      continue;
    }
    if (e.type == ExceptionType.skip) {
      skips.add(e);
    } else {
      changes.add(e);
      quantity = e.requestedQty ?? quantity; // null: "start milk again"
    }
  }
  return PlannedDelivery(
    milkType: sub.milkType,
    grade: sub.grade,
    quantityLitres: quantity,
    skipped: skips.any((s) => !changes.any((c) => _endsSkip(c, s))),
    slot: sub.slot,
  );
}

/// Whether [change] brings milk back on a day that both it and [skip] cover:
/// see the rules on [plannedDeliveriesForDate].
bool _endsSkip(DeliveryExceptionModel change, DeliveryExceptionModel skip) {
  if (!_created(change).isAfter(_created(skip))) return false;
  return change.appliesFrom == ExceptionScope.single ||
      (skip.appliesFrom == ExceptionScope.onward &&
          !change.date.isBefore(skip.date));
}

/// Whether the approved, open-ended [e] has been replaced by a newer
/// open-ended one that has started by [day] and covers all of [e]'s milk and
/// slots, or stopped by Admin before [day], so it no longer has any effect.
bool isReplacedBy(DeliveryExceptionModel e,
    List<DeliveryExceptionModel> exceptions, DateTime day) {
  final on = PriceModel.dateOnly(day);
  if (e.endDate != null && on.isAfter(e.endDate!)) return true;
  return exceptions.any((o) =>
      o.id != e.id &&
      o.status == ExceptionStatus.approved &&
      o.appliesFrom == ExceptionScope.onward &&
      _covers(o, on) &&
      (o.milkType == null || o.milkType == e.milkType) &&
      (o.slot == null || o.slot == e.slot) &&
      switch ((e.type, o.type)) {
        (ExceptionType.skip, ExceptionType.quantityChange) => _endsSkip(o, e),
        (ExceptionType.quantityChange, ExceptionType.skip) => false,
        _ => !o.isResume && _created(o).isAfter(_created(e)),
      });
}

/// The entries of [rows] on [day] for this milk and slot (null = all) that are
/// already marked delivered or not delivered. A customer can't ask to change
/// those any more.
List<DeliveryModel> markedDeliveries(
  List<DeliveryModel> rows, {
  required DateTime day,
  MilkType? milkType,
  DeliverySlot? slot,
}) =>
    [
      for (final r in rows)
        if (r.date == PriceModel.dateOnly(day) &&
            (r.status == DeliveryStatus.delivered ||
                r.status == DeliveryStatus.notDelivered) &&
            (milkType == null || r.milkType == milkType) &&
            (slot == null || r.timeSlot == slot))
          r,
    ];

bool _covers(DeliveryExceptionModel e, DateTime day) {
  return e.appliesFrom == ExceptionScope.onward
      ? !day.isBefore(e.date) &&
          (e.endDate == null || !day.isAfter(e.endDate!))
      : e.date == day;
}

/// When [e] was requested. Missing (not saved yet) counts as oldest.
DateTime _created(DeliveryExceptionModel e) =>
    e.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);

/// Sorts so the exception that should win ends up last: the one requested most
/// recently, and on a tie the one with the later date.
int _byRecency(DeliveryExceptionModel a, DeliveryExceptionModel b) {
  final byCreated = _created(a).compareTo(_created(b));
  return byCreated != 0 ? byCreated : a.date.compareTo(b.date);
}
