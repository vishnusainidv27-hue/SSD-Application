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
          return _ProfileBody(
              customerId: customerId,
              firestoreService: firestoreService,
              customer: customer);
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
              Text(c.name,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700)),
              Text(c.finalAddress.isEmpty ? c.societyName : c.finalAddress,
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center),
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
                      Text(
                          'Mobile number is your login ID — only Admin can change it.',
                          style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SectionHeader('Delivery', icon: Icons.local_shipping_outlined),
        _ShiftCard(customer: c, firestoreService: widget.firestoreService),
        // Bottle or bucket, set by SSD Farm (read-only here).
        _infoTile(
            c.packing == PackingType.bucket
                ? Icons.shopping_basket_outlined
                : Icons.local_drink_outlined,
            'Packing',
            c.packing == PackingType.bucket
                ? 'Bucket: each milk in one bucket of your quantity'
                : 'Bottles (1 L and 0.5 L)'),
        const SectionHeader('Contact', icon: Icons.contact_phone_outlined),
        _infoTile(Icons.phone_forwarded_outlined, 'Alternate number',
            c.alternateMobile.isEmpty ? 'Not set' : c.alternateMobile),
        const SectionHeader('Address', icon: Icons.home_outlined),
        _infoTile(Icons.apartment_outlined, 'Society', c.societyName),
        _infoTile(Icons.other_houses_outlined, 'Block / Floor / Flat',
            '${c.blockName.isEmpty ? '—' : c.blockName} / ${c.floor.isEmpty ? '—' : c.floor} / ${c.flatNumber.isEmpty ? '—' : c.flatNumber}'),
        _infoTile(Icons.flag_outlined, 'Landmark',
            c.landmark.isEmpty ? 'Not set' : c.landmark),
        _infoTile(
            Icons.place_outlined,
            'Map pin',
            c.hasLocation
                ? '${c.latitude!.toStringAsFixed(5)}, ${c.longitude!.toStringAsFixed(5)}'
                : 'Not set'),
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

/// The customer's delivery shift, with a way to ask for the other one.
/// The shift only changes once SSD Farm approves the request; until then the
/// card shows it as waiting and the shift stays as it was.
class _ShiftCard extends StatefulWidget {
  const _ShiftCard({required this.customer, required this.firestoreService});

  final CustomerModel customer;
  final FirestoreService firestoreService;

  @override
  State<_ShiftCard> createState() => _ShiftCardState();
}

class _ShiftCardState extends State<_ShiftCard> {
  late final Stream<List<ShiftRequestModel>> _requests =
      widget.firestoreService.watchShiftRequests(widget.customer.id);
  late final Stream<CustomerModel?> _customer =
      widget.firestoreService.watchCustomer(widget.customer.id);
  bool _sending = false;

  IconData _icon(DeliverySlot s) => s == DeliverySlot.morning
      ? Icons.wb_sunny_outlined
      : Icons.nights_stay_outlined;

  Future<void> _ask(DeliverySlot current) async {
    final to = current == DeliverySlot.morning
        ? DeliverySlot.evening
        : DeliverySlot.morning;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Change to ${to.label} shift?'),
        content: Text(
            'Your request goes to SSD Farm for approval. Until it is approved '
            'your milk keeps coming in the ${current.label} shift.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _sending = true);
    try {
      final sent = await widget.firestoreService.submitShiftRequest(
        customerId: widget.customer.id,
        fromShift: current,
        toShift: to,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(sent
            ? 'Request sent. We\'ll let you know once it is approved.'
            : 'You already have a shift request waiting for approval.'),
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not send the request. Please try again.')));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<CustomerModel?>(
      stream: _customer,
      builder: (context, custSnap) {
        final shift = custSnap.data?.shift ?? widget.customer.shift;
        return StreamBuilder<List<ShiftRequestModel>>(
          stream: _requests,
          builder: (context, snap) {
            final requests = snap.data ?? const <ShiftRequestModel>[];
            final pending = requests.where((r) => r.isPending).firstOrNull;
            final last = requests.where((r) => !r.isPending).firstOrNull;
            return Card(
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(_icon(shift)),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Delivery shift',
                                  style: theme.textTheme.bodySmall),
                              Text(shift.label,
                                  style: theme.textTheme.titleMedium),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (pending != null)
                      Row(
                        children: [
                          Icon(Icons.hourglass_top,
                              size: 18, color: theme.colorScheme.primary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Change to ${pending.toShift.label} requested. '
                              'Waiting for SSD Farm to approve.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      )
                    else ...[
                      if (last != null &&
                          last.status == ShiftRequestStatus.rejected)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Text(
                            'Your last request (${last.toShift.label}) was '
                            'not approved.'
                            '${(last.note ?? '').isEmpty ? '' : ' Note: ${last.note}'}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: _sending ? null : () => _ask(shift),
                        icon: const Icon(Icons.swap_horiz),
                        label: Text(
                            'Request ${shift == DeliverySlot.morning ? 'Evening' : 'Morning'} shift'),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
