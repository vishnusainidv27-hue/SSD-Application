import 'package:cloud_firestore/cloud_firestore.dart';

import 'delivery_slot.dart';

import 'price_model.dart';

/// Represents a milk subscription (Firestore collection: `subscriptions`).
/// Created at customer registration in Phase 2; frequency/date-effective
/// handling is extended in Phase 3.
enum MilkType { cow, buffalo }

class SubscriptionModel {
  final String id;
  final String customerId;
  final MilkType milkType;

  /// Which of [milkType]'s price grades (see [PriceModel.grade]) this
  /// customer is billed at — an Admin-only pricing concept, assigned when
  /// Admin sets up the subscription. Never shown to the customer: their app
  /// only ever displays [milkType] ("Cow"/"Buffalo").
  final String grade;
  final double quantityLitres; // e.g. 0.5, 1.0, 1.5, 2.0
  final String frequency; // daily / alternate / custom
  final DateTime startDate;
  final bool active;

  /// 'morning' (default), 'evening' or 'both'. See [DeliverySlot].
  final String timeSlot;

  static const String morning = 'morning';
  static const String evening = 'evening';
  static const String both = 'both';
  static const String defaultTimeSlot = morning;

  /// The delivery slots this subscription produces each day.
  List<DeliverySlot> get deliverySlots => switch (timeSlot) {
        evening => const [DeliverySlot.evening],
        both => const [DeliverySlot.morning, DeliverySlot.evening],
        _ => const [DeliverySlot.morning],
      };

  SubscriptionModel({
    required this.id,
    required this.customerId,
    required this.milkType,
    this.grade = PriceModel.defaultGrade,
    required this.quantityLitres,
    required this.frequency,
    required this.startDate,
    this.active = true,
    this.timeSlot = defaultTimeSlot,
  });

  factory SubscriptionModel.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return SubscriptionModel(
      id: doc.id,
      customerId: data['customerId'] as String? ?? '',
      milkType: MilkType.values.firstWhere(
        (t) => t.name == data['milkType'],
        orElse: () => MilkType.cow,
      ),
      grade: data['grade'] as String? ?? PriceModel.defaultGrade,
      quantityLitres: (data['quantityLitres'] as num?)?.toDouble() ?? 0,
      frequency: data['frequency'] as String? ?? 'daily',
      startDate:
          (data['startDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
      active: data['active'] as bool? ?? true,
      timeSlot: data['timeSlot'] as String? ?? defaultTimeSlot,
    );
  }

  Map<String, dynamic> toMap() => {
        'customerId': customerId,
        'milkType': milkType.name,
        'grade': grade,
        'quantityLitres': quantityLitres,
        'frequency': frequency,
        'startDate': Timestamp.fromDate(startDate),
        'active': active,
        'timeSlot': timeSlot,
      };
}
