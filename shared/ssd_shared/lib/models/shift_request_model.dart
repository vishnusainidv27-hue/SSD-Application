import 'package:cloud_firestore/cloud_firestore.dart';

import 'delivery_slot.dart';

enum ShiftRequestStatus { pending, approved, rejected }

/// A customer's request to change their delivery shift (Firestore collection
/// `shiftRequests`). The customer's shift ([CustomerModel.shift]) does not
/// change until Admin approves it in the Approval Queue; a rejected request
/// changes nothing. Kept apart from `deliveryExceptions` on purpose: those
/// are date-based and read by the delivery planner, and a shift change is
/// not.
class ShiftRequestModel {
  final String id;
  final String customerId;

  /// The customer's shift when they asked (for Admin's "Morning → Evening").
  final DeliverySlot fromShift;
  final DeliverySlot toShift;
  final ShiftRequestStatus status;

  /// Admin's uid once decided.
  final String? decidedBy;

  /// Admin's optional note, e.g. why it was rejected.
  final String? note;
  final DateTime? createdAt;

  /// When Admin answered it. Null while pending, and on requests answered
  /// before this was recorded.
  final DateTime? answeredAt;

  const ShiftRequestModel({
    this.id = '',
    required this.customerId,
    required this.fromShift,
    required this.toShift,
    this.status = ShiftRequestStatus.pending,
    this.decidedBy,
    this.note,
    this.createdAt,
    this.answeredAt,
  });

  bool get isPending => status == ShiftRequestStatus.pending;

  factory ShiftRequestModel.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return ShiftRequestModel(
      id: doc.id,
      customerId: data['customerId'] as String? ?? '',
      fromShift: DeliverySlot.fromName(data['fromShift'] as String?),
      toShift: DeliverySlot.fromName(data['toShift'] as String?),
      status: ShiftRequestStatus.values.firstWhere(
        (s) => s.name == data['status'],
        orElse: () => ShiftRequestStatus.pending,
      ),
      decidedBy: data['decidedBy'] as String?,
      note: data['note'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      answeredAt: (data['answeredAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toMap() => {
        'customerId': customerId,
        'fromShift': fromShift.name,
        'toShift': toShift.name,
        'status': status.name,
        'decidedBy': decidedBy,
        'note': note,
      };
}
