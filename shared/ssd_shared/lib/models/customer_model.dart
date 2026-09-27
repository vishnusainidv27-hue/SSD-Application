import 'package:cloud_firestore/cloud_firestore.dart';

import 'subscription_model.dart';

/// Represents a customer document (Firestore collection: `customers`).
/// Built in Phase 2 – Admin Customer Onboarding.
///
/// The document id is the customer's Firebase Auth uid, so it maps 1:1 onto
/// the `users/{uid}` profile created by `AuthService.createUserAccount`.
class CustomerModel {
  final String id;
  final String name;
  final String mobile;
  final String alternateMobile;
  final String societyName;
  final String blockName;
  final String floor;
  final String flatNumber;
  final String landmark;
  final String finalAddress;
  final double? latitude;
  final double? longitude;
  final String? assignedDeliveryBoyId;

  /// Milk types this customer has a subscription for. Denormalised from the
  /// `subscriptions` collection so the customer list can filter by milk type
  /// without reading every subscription.
  final List<MilkType> milkTypes;
  final bool active;
  final DateTime? createdAt;

  /// A small profile photo, base64-encoded and stored directly on this
  /// document — not a separate file. Firebase Storage isn't enabled on the
  /// Spark plan (Requirements §2.4), so `EditProfileScreen` compresses the
  /// picked image down to a few tens of KB before saving here, comfortably
  /// inside Firestore's 1 MiB document limit. Null/empty means no photo set.
  final String? profilePhotoBase64;

  CustomerModel({
    required this.id,
    required this.name,
    required this.mobile,
    this.alternateMobile = '',
    required this.societyName,
    required this.blockName,
    required this.floor,
    required this.flatNumber,
    required this.landmark,
    required this.finalAddress,
    this.latitude,
    this.longitude,
    this.assignedDeliveryBoyId,
    this.milkTypes = const [],
    this.active = true,
    this.createdAt,
    this.profilePhotoBase64,
  });

  bool get hasLocation => latitude != null && longitude != null;

  CustomerModel copyWith({
    String? name,
    String? alternateMobile,
    String? societyName,
    String? blockName,
    String? floor,
    String? flatNumber,
    String? landmark,
    String? finalAddress,
    double? latitude,
    double? longitude,
    Object? profilePhotoBase64 = _unset,
  }) =>
      CustomerModel(
        id: id,
        name: name ?? this.name,
        mobile: mobile,
        alternateMobile: alternateMobile ?? this.alternateMobile,
        societyName: societyName ?? this.societyName,
        blockName: blockName ?? this.blockName,
        floor: floor ?? this.floor,
        flatNumber: flatNumber ?? this.flatNumber,
        landmark: landmark ?? this.landmark,
        finalAddress: finalAddress ?? this.finalAddress,
        latitude: latitude ?? this.latitude,
        longitude: longitude ?? this.longitude,
        assignedDeliveryBoyId: assignedDeliveryBoyId,
        milkTypes: milkTypes,
        active: active,
        createdAt: createdAt,
        profilePhotoBase64: identical(profilePhotoBase64, _unset)
            ? this.profilePhotoBase64
            : profilePhotoBase64 as String?,
      );

  static const Object _unset = Object();

  /// Builds the readable "Final Address" from the structured fields, e.g.
  /// "Flat 402, Floor 4, Block C, Green Valley Society, Near City Hospital".
  /// Blank fields are skipped.
  static String buildFinalAddress({
    required String societyName,
    required String blockName,
    required String floor,
    required String flatNumber,
    required String landmark,
  }) {
    String? part(String prefix, String value) {
      final v = value.trim();
      return v.isEmpty ? null : '$prefix$v';
    }

    return [
      part('Flat ', flatNumber),
      part('Floor ', floor),
      part('Block ', blockName),
      part('', societyName),
      part('', landmark),
    ].whereType<String>().join(', ');
  }

  factory CustomerModel.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return CustomerModel(
      id: doc.id,
      name: data['name'] as String? ?? '',
      mobile: data['mobile'] as String? ?? '',
      alternateMobile: data['alternateMobile'] as String? ?? '',
      societyName: data['societyName'] as String? ?? '',
      blockName: data['blockName'] as String? ?? '',
      floor: data['floor'] as String? ?? '',
      flatNumber: data['flatNumber'] as String? ?? '',
      landmark: data['landmark'] as String? ?? '',
      finalAddress: data['finalAddress'] as String? ?? '',
      latitude: (data['latitude'] as num?)?.toDouble(),
      longitude: (data['longitude'] as num?)?.toDouble(),
      assignedDeliveryBoyId: data['assignedDeliveryBoyId'] as String?,
      milkTypes: [
        for (final name in (data['milkTypes'] as List<dynamic>? ?? const []))
          for (final type in MilkType.values)
            if (type.name == name) type,
      ],
      active: data['active'] as bool? ?? true,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      profilePhotoBase64: data['profilePhotoBase64'] as String?,
    );
  }

  /// Firestore representation. `createdAt` is deliberately omitted so updates
  /// never overwrite it; [FirestoreService.createCustomer] sets it on create.
  Map<String, dynamic> toMap() => {
        'name': name,
        'mobile': mobile,
        'alternateMobile': alternateMobile,
        'societyName': societyName,
        'blockName': blockName,
        'floor': floor,
        'flatNumber': flatNumber,
        'landmark': landmark,
        'finalAddress': finalAddress,
        'latitude': latitude,
        'longitude': longitude,
        'assignedDeliveryBoyId': assignedDeliveryBoyId,
        'milkTypes': [for (final t in milkTypes) t.name],
        'active': active,
        'profilePhotoBase64': profilePhotoBase64,
      };
}
