import 'package:flutter/material.dart';
import 'package:ssd_shared/ssd_shared.dart';

import 'edit_profile_screen.dart';

/// View-only display of the signed-in customer's profile (Requirements
/// §5.6). Everything here except mobile number is editable via the pencil
/// button, which opens [EditProfileScreen] — mobile number and password are
/// never shown as editable anywhere in this app; only Admin can change them.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    required this.customerId,
    required this.firestoreService,
  });

  final String customerId;
  final FirestoreService firestoreService;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My profile')),
      body: FutureBuilder<CustomerModel?>(
        future: firestoreService.getCustomer(customerId),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load your profile. Check your connection.',
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final customer = snapshot.data;
          if (customer == null) {
            return const EmptyState(
              icon: Icons.person_off_outlined,
              message: 'Profile not found. Contact Admin.',
            );
          }
          return _ProfileBody(customerId: customerId, firestoreService: firestoreService, customer: customer);
        },
      ),
    );
  }
}

class _ProfileBody extends StatefulWidget {
  const _ProfileBody({
    required this.customerId,
    required this.firestoreService,
    required this.customer,
  });

  final String customerId;
  final FirestoreService firestoreService;
  final CustomerModel customer;

  @override
  State<_ProfileBody> createState() => _ProfileBodyState();
}

class _ProfileBodyState extends State<_ProfileBody> {
  late CustomerModel _customer = widget.customer;

  Future<void> _edit() async {
    final updated = await Navigator.of(context).push<CustomerModel>(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(
          customer: _customer,
          firestoreService: widget.firestoreService,
        ),
      ),
    );
    if (updated != null) setState(() => _customer = updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = _customer;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Center(
          child: Column(
            children: [
              CustomerAvatar(customer: c, radius: 48),
              const SizedBox(height: AppSpacing.sm),
              Text(c.name, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text(c.finalAddress.isEmpty ? c.societyName : c.finalAddress,
                  style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
            ],
          ),
        ),
        const SectionHeader('Login', icon: Icons.lock_outline, topGap: true),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                const Icon(Icons.phone_outlined),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.mobile, style: theme.textTheme.titleMedium),
                      Text('Mobile number is your login ID — only Admin can change it.',
                          style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SectionHeader('Delivery', icon: Icons.local_shipping_outlined),
        _infoTile(
            c.shift == DeliverySlot.morning
                ? Icons.wb_sunny_outlined
                : Icons.nights_stay_outlined,
            'Delivery shift',
            '${c.shift.label} · set by SSD Farm. Contact us to change it.'),
        const SectionHeader('Contact', icon: Icons.contact_phone_outlined),
        _infoTile(Icons.phone_forwarded_outlined, 'Alternate number',
            c.alternateMobile.isEmpty ? 'Not set' : c.alternateMobile),
        const SectionHeader('Address', icon: Icons.home_outlined),
        _infoTile(Icons.apartment_outlined, 'Society', c.societyName),
        _infoTile(Icons.other_houses_outlined, 'Block / Floor / Flat',
            '${c.blockName.isEmpty ? '—' : c.blockName} / ${c.floor.isEmpty ? '—' : c.floor} / ${c.flatNumber.isEmpty ? '—' : c.flatNumber}'),
        _infoTile(Icons.flag_outlined, 'Landmark', c.landmark.isEmpty ? 'Not set' : c.landmark),
        _infoTile(Icons.place_outlined, 'Map pin',
            c.hasLocation ? '${c.latitude!.toStringAsFixed(5)}, ${c.longitude!.toStringAsFixed(5)}' : 'Not set'),
        const SizedBox(height: AppSpacing.lg),
        FilledButton.icon(
          onPressed: _edit,
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit profile'),
        ),
      ],
    );
  }

  Widget _infoTile(IconData icon, String label, String value) {
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        subtitle: Text(value),
      ),
    );
  }
}

