import 'package:flutter/material.dart';

import '../models/customer_model.dart';
import '../theme/app_theme.dart';

/// A customer's initial in a coloured circle. Reused everywhere a customer's
/// identity is shown: the Customer App's own home/profile screens, and
/// Admin's customer list.
class CustomerAvatar extends StatelessWidget {
  const CustomerAvatar(
      {super.key, required this.customer, required this.radius});

  final CustomerModel customer;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final initial = customer.name.trim().isEmpty
        ? '?'
        : customer.name.trim()[0].toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppTheme.brandNavy,
      child: Text(initial,
          style: TextStyle(
              color: Colors.white,
              fontSize: radius * 0.6,
              fontWeight: FontWeight.w700)),
    );
  }
}
