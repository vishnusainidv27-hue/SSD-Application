import 'package:cloud_firestore/cloud_firestore.dart';

import 'delivery_slot.dart';
import 'price_model.dart';
import 'subscription_model.dart';

/// What an exception does to a day's delivery.
enum ExceptionType { skip, quantityChange }

/// Whether it covers just [DeliveryExceptionModel.date] or that date onward
/// until changed (customer requests; Admin-created exceptions are `single`).
enum ExceptionScope { single, onward }

enum ExceptionStatus { pending, approved, rejected }

/// A date-specific change to a customer's normal delivery plan (Firestore
/// collection: `deliveryExceptions`). Admin-created exceptions (Phase 3) are
/// saved as `approved` under a deterministic id (one per customer + date +
/// milk type + kind, so setting it again edits in place). Customer requests
/// (Phase 5) start as `pending` under an auto-generated id instead — a
/// customer may legitimately submit the same date/type more than once (e.g.
/// after a rejection), and each attempt must stay in their history rather
/// than overwrite the last one. Requirements §4.2.4, §4.7, §5.5.
///
/// A null [milkType] means every milk type, and a null [slot] means both
/// delivery slots. So a skip with both null skips the whole day (the Admin
/// calendar's "No delivery"), while a customer can skip just one line, e.g.
/// cow in the evening. Both kinds can cover one day, a range (one record per
/// day under a shared [groupId]) or a date onward. Which one applies when
/// several cover the same day is decided in `plannedDeliveriesForDate`.
class DeliveryExceptionModel {
  final String id;
  final String customerId;
  final DateTime date;
  final ExceptionType type;
  final MilkType? milkType; // null = all milk types
  final DeliverySlot? slot; // null = both delivery slots
  /// Litres, quantityChange only. Null on a quantityChange means "start milk
  /// again": it ends an open-ended skip and keeps the usual quantity (see
  /// [isResume]).
  final double? requestedQty;
  final ExceptionScope appliesFrom;
  final ExceptionStatus status;
  final String? approvedBy;
  final String? note;
  final DateTime? createdAt;

  /// When Admin last answered or modified it. Null while pending, and on
  /// requests answered before this was recorded.
  final DateTime? answeredAt;

  /// The last day of an [ExceptionScope.onward] change that Admin stopped
  /// (see `FirestoreService.cancelApprovedRequests`). Null = still running.
  final DateTime? endDate;

  /// Shared by the one-per-day requests a customer sends together (a skip
  /// for several days in a row), so Admin can approve or reject them as one
  /// and the customer can edit or cancel them as one. Null for a single
  /// request and for everything written before this existed.
  final String? groupId;

  DeliveryExceptionModel({
    String? id,
    required this.customerId,
    required DateTime date,
    required this.type,
    MilkType? milkType,
    this.slot,
    this.requestedQty,
    ExceptionScope appliesFrom = ExceptionScope.single,
    this.status = ExceptionStatus.approved,
    this.approvedBy,
    this.note,
    this.createdAt,
    this.answeredAt,
    this.endDate,
    this.groupId,
  })  : date = PriceModel.dateOnly(date),
        milkType = milkType,
        appliesFrom = appliesFrom,
        id = id ?? idFor(customerId, date, milkType, type, slot);

  /// Whether Admin set this directly (calendar) rather than a customer asking
  /// for it: Admin's are saved under the deterministic id.
  bool get isAdminMade => id == idFor(customerId, date, milkType, type, slot);

  /// A "start milk again" request, which ends an open-ended skip.
  bool get isResume =>
      type == ExceptionType.quantityChange && requestedQty == null;

  /// Deterministic id used for Admin-direct exceptions: one per customer +
  /// date + milk type + kind, so re-saving overwrites instead of duplicating.
  /// Not used for customer-submitted requests — see the class doc.
  static String idFor(
      String customerId, DateTime date, MilkType? milkType, ExceptionType type,
      [DeliverySlot? slot]) {
    final d = '${date.year}'
        '${date.month.toString().padLeft(2, '0')}'
        '${date.day.toString().padLeft(2, '0')}';
    final kind = type == ExceptionType.skip ? 'skip' : 'qty';
    final slotPart = slot == null ? '' : '_${slot.name}';
    return '${customerId}_${d}_${kind}_${milkType?.name ?? 'all'}$slotPart';
  }

  factory DeliveryExceptionModel.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    final date = data['date'] as Timestamp?;
    final milk = data['milkType'] as String?;
    return DeliveryExceptionModel(
      id: doc.id,
      customerId: data['customerId'] as String? ?? '',
      date: date == null ? DateTime.now() : PriceModel.dayFromTimestamp(date),
      type: ExceptionType.values.firstWhere(
        (t) => t.name == data['type'],
        orElse: () => ExceptionType.skip,
      ),
      milkType: milk == null
          ? null
          : MilkType.values
              .firstWhere((t) => t.name == milk, orElse: () => MilkType.cow),
      slot: data['slot'] == null
          ? null
          : DeliverySlot.fromName(data['slot'] as String?),
      requestedQty: (data['requestedQty'] as num?)?.toDouble(),
      appliesFrom: ExceptionScope.values.firstWhere(
        (s) => s.name == data['appliesFrom'],
        orElse: () => ExceptionScope.single,
      ),
      status: ExceptionStatus.values.firstWhere(
        (s) => s.name == data['status'],
        orElse: () => ExceptionStatus.pending,
      ),
      approvedBy: data['approvedBy'] as String?,
      note: data['note'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      groupId: data['groupId'] as String?,
      answeredAt: (data['answeredAt'] as Timestamp?)?.toDate(),
      endDate: data['endDate'] == null
          ? null
          : PriceModel.dayFromTimestamp(data['endDate'] as Timestamp),
    );
  }

  /// Firestore representation. `createdAt` and `answeredAt` are set by the
  /// service.
  Map<String, dynamic> toMap() => {
        'customerId': customerId,
        'date': PriceModel.dayToTimestamp(date),
        'type': type.name,
        'milkType': milkType?.name,
        'slot': slot?.name,
        'requestedQty': requestedQty,
        'appliesFrom': appliesFrom.name,
        'status': status.name,
        'approvedBy': approvedBy,
        'note': note,
        if (groupId != null) 'groupId': groupId,
        if (endDate != null) 'endDate': PriceModel.dayToTimestamp(endDate!),
      };
}

/// Customer requests bunched for display: requests that share a
/// [DeliveryExceptionModel.groupId] become one entry (sorted by date), every
/// other request is its own entry. Days of a group that Admin later answered or
/// changed differently (e.g. cancelled from today on) become their own entry.
/// Keeps the order of first appearance.
List<List<DeliveryExceptionModel>> groupRequests(
    List<DeliveryExceptionModel> requests) {
  final groups = <String, List<DeliveryExceptionModel>>{};
  for (final r in requests) {
    final key = r.groupId == null
        ? 'single:${r.id}'
        : '${r.groupId}|${r.status.name}|${r.requestedQty}';
    groups.putIfAbsent(key, () => []).add(r);
  }
  return [
    for (final g in groups.values) g..sort((a, b) => a.date.compareTo(b.date)),
  ];
}
