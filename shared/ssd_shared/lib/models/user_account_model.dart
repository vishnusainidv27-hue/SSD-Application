import 'package:cloud_firestore/cloud_firestore.dart';

/// Any login in the system, read from `users/{uid}` (doc id = Auth uid). Used
/// by Admin's Users screen, which lists every role (customers, delivery boys,
/// admins). Narrower role-specific views live in [DeliveryBoyModel] and
/// [CustomerModel].
class UserAccountModel {
  final String id;
  final String name;
  final String mobile;
  final String role;
  final bool active;

  const UserAccountModel({
    required this.id,
    required this.name,
    required this.mobile,
    required this.role,
    required this.active,
  });

  factory UserAccountModel.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return UserAccountModel(
      id: doc.id,
      name: data['name'] as String? ?? '',
      mobile: data['mobile'] as String? ?? '',
      role: data['role'] as String? ?? '',
      active: data['active'] as bool? ?? true,
    );
  }
}
