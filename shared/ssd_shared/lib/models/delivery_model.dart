import 'delivery_slot.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'price_model.dart';
import 'subscription_model.dart';

/// Represents one day's delivery record (Firestore collection: `deliveries`).
/// One document per customer + date + milk type. `fromFirestore`/`toMap`
/// landed in Phase 4 so the Customer App's history/bill screens could already
/// read them; Phase 6 (Delivery Boy daily workflow) is what actually creates
/// and marks them — see `DeliveryPlanningService.generateDeliveriesForDate`
/// and `FirestoreService.markDelivery`.
enum DeliveryStatus { pending, delivered, notDelivered, skipped }

class DeliveryModel {
  final String id;
  final String customerId;
  final DateTime date;
  final MilkType milkType;

  /// The price grade [rateApplied] was looked up at (Admin-only concept —
  /// never shown to the customer). Stamped here purely for audit/traceability
  /// so Admin can confirm which grade's rate a given day was billed at; not
  /// part of this document's id (a customer has exactly one grade per milk
  /// type at any time, so it can't collide).
  final String grade;
  final double quantityLitres;

  /// The quantity this entry had before it was skipped. A skipped row has
  /// [quantityLitres] 0, so this is what comes back when the skip is undone
  /// (see `DeliveryPlanningService.quantityToRestore`). Null on rows that
  /// aren't skipped, and on rows skipped before this field existed.
  final double? quantityBeforeSkip;

  /// The planned quantity, set only when the delivery boy gave a different
  /// one at the door (then [quantityLitres] is what was really given, and
  /// billed). Undoing the mark puts this back. Null otherwise.
  final double? plannedLitres;
  final double rateApplied;
  final DeliveryStatus status;
  final String? remark;
  final String? deliveryBoyId;

  /// When the delivery boy actually marked this entry (delivered/not
  /// delivered) — null while still `pending`/`skipped`.
  final DateTime? markedAt;

  DeliveryModel({
    required this.customerId,
    required DateTime date,
    required this.milkType,
    this.grade = PriceModel.defaultGrade,
    required this.quantityLitres,
    this.quantityBeforeSkip,
    this.plannedLitres,
    required this.rateApplied,
    required this.status,
    this.remark,
    this.deliveryBoyId,
    this.markedAt,
    this.timeSlot = DeliverySlot.morning,
    this.removed = false,
  })  : date = PriceModel.dateOnly(date),
        id = idFor(customerId, date, milkType, timeSlot);

  /// Morning or evening. A customer with a morning and an evening milk line has
  /// one row per line per slot each day.
  /// Callers that re-mark an existing row must pass its [timeSlot], or the
  /// mark lands on the wrong (morning) row.
  final DeliverySlot timeSlot;

  /// True when this not-yet-delivered row no longer belongs on anyone's list:
  /// the customer was deactivated, lost their delivery boy, or no longer takes
  /// this milk line. Set by [DeliveryPlanningService.syncDeliveries] instead of
  /// deleting the row, so nothing is ever lost; a removed row is kept as
  /// `skipped` with quantity 0 and comes back if the customer is reactivated.
  /// [FirestoreService]'s delivery reads hide removed rows.
  final bool removed;

  double get amount => quantityLitres * rateApplied;

  /// The quantity planned for this entry, whatever was given at the door.
  double get originalLitres => plannedLitres ?? quantityLitres;

  static String _litres(double q) =>
      '${q == q.roundToDouble() ? q.toStringAsFixed(0) : q} L';

  /// This entry as marked by [deliveryBoyId]. [givenLitres] is what the
  /// customer really took when it differs from the plan: the plan is kept in
  /// [plannedLitres] and the remark says what changed, so Admin and the
  /// customer both see it. A not-delivered entry goes back to the plan.
  DeliveryModel markedByDeliveryBoy(
    DeliveryStatus status, {
    required String deliveryBoyId,
    double? givenLitres,
    String? remark,
  }) {
    final planned = originalLitres;
    final litres = status == DeliveryStatus.delivered
        ? givenLitres ?? planned
        : planned;
    final changed = litres != planned;
    return DeliveryModel(
      customerId: customerId,
      date: date,
      milkType: milkType,
      grade: grade,
      quantityLitres: litres,
      plannedLitres: changed ? planned : null,
      rateApplied: rateApplied,
      status: status,
      remark: changed
          ? 'Quantity changed at delivery: '
              '${_litres(planned)} → ${_litres(litres)}'
          : remark,
      deliveryBoyId: deliveryBoyId,
      timeSlot: timeSlot,
    );
  }

  /// This entry with [litres] as its quantity; everything else unchanged.
  DeliveryModel withQuantity(double litres) => DeliveryModel(
        customerId: customerId,
        date: date,
        milkType: milkType,
        grade: grade,
        quantityLitres: litres,
        quantityBeforeSkip: quantityBeforeSkip,
        plannedLitres: plannedLitres,
        rateApplied: rateApplied,
        status: status,
        remark: remark,
        deliveryBoyId: deliveryBoyId,
        markedAt: markedAt,
        timeSlot: timeSlot,
        removed: removed,
      );

  /// Deterministic id so a delivery boy re-marking the same customer + date +
  /// milk type overwrites rather than duplicates it.
  ///
  /// Morning keeps the original id (no suffix), so rows written before time
  /// slots existed still match; evening gets a `_evening` suffix.
  static String idFor(String customerId, DateTime date, MilkType milkType,
      [DeliverySlot slot = DeliverySlot.morning]) {
    final day = PriceModel.dateOnly(date);
    final d = '${day.year}${day.month.toString().padLeft(2, '0')}'
        '${day.day.toString().padLeft(2, '0')}';
    final base = '${customerId}_${d}_${milkType.name}';
    return slot == DeliverySlot.morning ? base : '${base}_evening';
  }

  factory DeliveryModel.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    final date = data['date'] as Timestamp?;
    return DeliveryModel(
      customerId: data['customerId'] as String? ?? '',
      date: date == null ? DateTime.now() : PriceModel.dayFromTimestamp(date),
      milkType: MilkType.values.firstWhere(
        (t) => t.name == data['milkType'],
        orElse: () => MilkType.cow,
      ),
      grade: data['grade'] as String? ?? PriceModel.defaultGrade,
      quantityLitres: (data['quantityLitres'] as num?)?.toDouble() ?? 0,
      quantityBeforeSkip: (data['quantityBeforeSkip'] as num?)?.toDouble(),
      plannedLitres: (data['plannedLitres'] as num?)?.toDouble(),
      rateApplied: (data['rateApplied'] as num?)?.toDouble() ?? 0,
      status: DeliveryStatus.values.firstWhere(
        (s) => s.name == data['status'],
        orElse: () => DeliveryStatus.pending,
      ),
      remark: data['remark'] as String?,
      deliveryBoyId: data['deliveryBoyId'] as String?,
      markedAt: (data['markedAt'] as Timestamp?)?.toDate(),
      timeSlot: DeliverySlot.fromName(data['timeSlot'] as String?),
      removed: data['removed'] == true,
    );
  }

  /// Firestore representation. Pass [markStatus] when actually marking a
  /// delivery so `markedAt` is set to the server time; omit it (as
  /// [DeliveryPlanningService] does when first generating the day's
  /// placeholder rows) to leave `markedAt` untouched.
  Map<String, dynamic> toMap({bool markStatus = false}) => {
        'customerId': customerId,
        'date': PriceModel.dayToTimestamp(date),
        'milkType': milkType.name,
        'grade': grade,
        'quantityLitres': quantityLitres,
        if (quantityBeforeSkip != null)
          'quantityBeforeSkip': quantityBeforeSkip,
        if (plannedLitres != null) 'plannedLitres': plannedLitres,
        'rateApplied': rateApplied,
        'status': status.name,
        'remark': remark,
        'deliveryBoyId': deliveryBoyId,
        'timeSlot': timeSlot.name,
        'removed': removed,
        if (markStatus) 'markedAt': FieldValue.serverTimestamp(),
      };
}
