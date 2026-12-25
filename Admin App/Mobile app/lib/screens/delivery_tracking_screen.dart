import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

import 'customer_day_screen.dart';

/// Admin's day-wise, society-wise, delivery-boy-wise view of today's (or any
/// day's) deliveries, with a live totals dashboard (Requirements §4.4).
///
/// There is no server-side cron on the Spark plan (Requirements §2.4), so
/// nothing creates a day's `deliveries` rows automatically at midnight — this
/// screen generates them itself, once, the first time Admin opens it for a
/// given day (and lets Admin re-run it with Refresh). It's safe to re-run:
/// [DeliveryPlanningService] never overwrites a marked or Admin-corrected row.
/// Unmarked rows from today on are synced to each customer's current setup
/// (quantity, milk, delivery boy), and a deactivated customer's rows are
/// hidden (flagged `removed`, never deleted).
class DeliveryTrackingScreen extends StatefulWidget {
  const DeliveryTrackingScreen({
    super.key,
    required this.firestoreService,
    required this.planningService,
    this.authService,
  });

  final FirestoreService firestoreService;
  final DeliveryPlanningService planningService;

  /// Used by the day editor (who approved a change). Defaults to the signed-in
  /// Firebase user.
  final AuthService? authService;

  @override
  State<DeliveryTrackingScreen> createState() => _DeliveryTrackingScreenState();
}

final DateFormat _dateFormat = DateFormat('EEE, dd-MMM-yyyy');

String _milkLabel(MilkType t) => t == MilkType.cow ? 'Cow' : 'Buffalo';

String _statusLabel(DeliveryStatus s) => switch (s) {
      DeliveryStatus.delivered => 'Delivered',
      DeliveryStatus.notDelivered => 'Not delivered',
      DeliveryStatus.skipped => 'Skipped',
      DeliveryStatus.pending => 'Pending',
    };

Color _statusColor(BuildContext context, DeliveryStatus s) {
  final scheme = Theme.of(context).colorScheme;
  return switch (s) {
    DeliveryStatus.delivered => scheme.tertiary,
    DeliveryStatus.notDelivered => scheme.error,
    DeliveryStatus.skipped => scheme.outline,
    DeliveryStatus.pending => scheme.primary,
  };
}

class _DeliveryTrackingScreenState extends State<DeliveryTrackingScreen> {
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  bool _generating = false;
  String? _error;

  // Filters
  String? _society;
  String? _deliveryBoyId;
  MilkType? _milkType;
  DeliveryStatus? _status;
  DeliverySlot? _slot;

  Stream<List<DeliveryModel>> get _deliveries =>
      widget.firestoreService.watchAllDeliveriesForDate(_date);

  @override
  void initState() {
    super.initState();
    _generate();
  }

  Future<void> _generate() async {
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      await widget.planningService.generateDeliveriesForDate(_date);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not generate today\'s list. Check your connection and '
                'tap Refresh.');
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  /// Admin can change any row, on any date: quick Mark delivered / not
  /// delivered for today and past days, and "Edit this day" (quantity, skip,
  /// status, or planned changes for a future day) through [CustomerDayScreen].
  Future<void> _openMarkSheet(
      DeliveryModel d, String name, CustomerModel? customer) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final canMark = !d.date.isAfter(today);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(name, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('${_milkLabel(d.milkType)} · ${d.quantityLitres} L · '
                  '${_dateFormat.format(d.date)}'),
              const SizedBox(height: 16),
              if (canMark) ...[
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    _mark(d, DeliveryStatus.delivered);
                  },
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Mark delivered'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.of(sheetContext).pop();
                    final reason = await _pickReason();
                    if (reason != null) {
                      _mark(d, DeliveryStatus.notDelivered, remark: reason);
                    }
                  },
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Mark not delivered…'),
                ),
                const SizedBox(height: 8),
              ],
              OutlinedButton.icon(
                onPressed: customer == null
                    ? null
                    : () {
                        Navigator.of(sheetContext).pop();
                        _openDay(customer, d.date);
                      },
                icon: const Icon(Icons.edit_calendar_outlined),
                label: Text(canMark
                    ? 'Edit this day (quantity, skip, status)…'
                    : 'Edit this day (quantity, skip)…'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDay(CustomerModel customer, DateTime date) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CustomerDayScreen(
        customer: customer,
        date: date,
        authService: widget.authService ?? AuthService(),
        firestoreService: widget.firestoreService,
        pricingService: widget.planningService.pricingService,
      ),
    ));
  }

  Future<String?> _pickReason() => showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Reason'),
          children: [
            for (final reason in const [
              'Customer not home',
              'Gate locked',
              'Customer refused',
              'Other',
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(reason),
                child: Text(reason),
              ),
          ],
        ),
      );

  Future<void> _mark(DeliveryModel entry, DeliveryStatus status,
      {String? remark}) async {
    try {
      // A skipped entry is stored with 0 L: put its real quantity back, and
      // ask if it isn't known, so nothing is ever marked delivered at 0 L.
      // Not delivered goes back to the plan if the delivery boy had given a
      // different quantity.
      double? qty = await widget.planningService.quantityToRestore(
          status == DeliveryStatus.delivered
              ? entry
              : entry.withQuantity(entry.originalLitres));
      if (!mounted) return;
      if (qty <= 0) qty = await askQuantity(context, 0);
      if (qty == null) return;
      final d = entry.withQuantity(qty);
      await widget.firestoreService.markDelivery(DeliveryModel(
        customerId: d.customerId,
        date: d.date,
        milkType: d.milkType,
        grade: d.grade,
        quantityLitres: d.quantityLitres,
        rateApplied: d.rateApplied,
        status: status,
        remark: remark,
        deliveryBoyId: d.deliveryBoyId,
        timeSlot: d.timeSlot,
      ));
      // Keep any bill already made for this day's period in step.
      await widget.planningService.pricingService
          .refreshBills(d.customerId, d.date);
      // Admin changed this day, so tell the customer (in-app notification).
      widget.firestoreService
          .notify(
            targetUserRef: d.customerId,
            type: 'deliveryChanged',
            message: 'SSD Farm updated your delivery for '
                '${DateFormat('EEE, dd MMM').format(d.date)}: '
                '${d.timeSlot.label} ${_milkLabel(d.milkType)} marked '
                '${status == DeliveryStatus.delivered ? 'delivered (${d.quantityLitres} L)' : 'not delivered (${remark ?? ''})'}.',
          )
          .catchError((_) {});
      _showMessage(status == DeliveryStatus.delivered
          ? 'Marked delivered (${d.quantityLitres} L).'
          : 'Marked not delivered.');
    } catch (_) {
      _showMessage('Could not save. Please try again.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_date.year - 1),
      lastDate: DateTime(_date.year + 1),
    );
    if (picked == null) return;
    setState(() => _date = DateUtils.dateOnly(picked));
    _generate();
  }

  Widget _totalsCard(List<DeliveryModel> deliveries) {
    final planned = deliveries.fold<double>(
        0,
        (sum, d) =>
            sum + (d.status == DeliveryStatus.skipped ? 0 : d.quantityLitres));
    final delivered = deliveries.fold<double>(
        0,
        (sum, d) =>
            sum +
            (d.status == DeliveryStatus.delivered ? d.quantityLitres : 0));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _stat('Planned', '${planned.toStringAsFixed(1)} L'),
            _stat('Delivered', '${delivered.toStringAsFixed(1)} L'),
            _stat('Entries', '${deliveries.length}'),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(value, style: theme.textTheme.headlineSmall),
        Text(label, style: theme.textTheme.bodySmall),
      ],
    );
  }

  Widget _filters(List<String> societies, List<DeliveryBoyModel> boys) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          for (final s in DeliveryStatus.values) ...[
            FilterChip(
              label: Text(_statusLabel(s)),
              selected: _status == s,
              onSelected: (on) => setState(() => _status = on ? s : null),
            ),
            const SizedBox(width: 8),
          ],
          for (final s in DeliverySlot.values) ...[
            FilterChip(
              label: Text(s.label),
              selected: _slot == s,
              onSelected: (on) => setState(() => _slot = on ? s : null),
            ),
            const SizedBox(width: 8),
          ],
          for (final t in MilkType.values) ...[
            FilterChip(
              label: Text(_milkLabel(t)),
              selected: _milkType == t,
              onSelected: (on) => setState(() => _milkType = on ? t : null),
            ),
            const SizedBox(width: 8),
          ],
          if (boys.isNotEmpty)
            PopupMenuButton<String?>(
              tooltip: 'Filter by delivery boy',
              onSelected: (v) => setState(() => _deliveryBoyId = (v == null || v.isEmpty) ? null : v),
              itemBuilder: (_) => [
                const PopupMenuItem<String?>(
                    value: '', child: Text('All delivery boys')),
                for (final b in boys)
                  PopupMenuItem<String?>(value: b.id, child: Text(b.name)),
              ],
              child: Chip(
                avatar: const Icon(Icons.two_wheeler_outlined, size: 18),
                label: Text(boys
                        .where((b) => b.id == _deliveryBoyId)
                        .firstOrNull
                        ?.name ??
                    'Delivery boy'),
              ),
            ),
          if (societies.isNotEmpty) ...[
            const SizedBox(width: 8),
            PopupMenuButton<String?>(
              tooltip: 'Filter by society',
              onSelected: (v) => setState(() => _society = (v == null || v.isEmpty) ? null : v),
              itemBuilder: (_) => [
                const PopupMenuItem<String?>(
                    value: '', child: Text('All societies')),
                for (final s in societies)
                  PopupMenuItem<String?>(value: s, child: Text(s)),
              ],
              child: Chip(
                avatar: const Icon(Icons.apartment_outlined, size: 18),
                label: Text(_society ?? 'Society'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Delivery tracking'),
        actions: [
          IconButton(
            tooltip: 'Refresh (generate any missing entries)',
            icon: _generating
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: _generating ? null : _generate,
          ),
        ],
      ),
      body: StreamBuilder<List<DeliveryModel>>(
        stream: _deliveries,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load deliveries. Check your '
                  'connection and Firestore rules.',
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snapshot.data!;
          return FutureBuilder<Map<String, CustomerModel>>(
            future: _customerLookup(rows),
            builder: (context, custSnap) {
              if (!custSnap.hasData) {
                // Wait for names rather than flashing customer ids.
                return const Center(child: CircularProgressIndicator());
              }
              final customers = custSnap.data!;
              // A deleted customer's rows (their history is kept as a
              // financial record) have no profile to show a name for, so
              // they are left out of the list and the totals.
              final all = [
                for (final d in rows)
                  if (customers.containsKey(d.customerId)) d,
              ];
              final hiddenDeleted = rows.length - all.length;
              final societies = {
                for (final c in customers.values)
                  if (c.societyName.trim().isNotEmpty) c.societyName.trim(),
              }.toList()
                ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

              return StreamBuilder<List<DeliveryBoyModel>>(
                stream: widget.firestoreService.watchDeliveryBoys(),
                builder: (context, boySnap) {
                  final boys = boySnap.data ?? const <DeliveryBoyModel>[];
                  final shown = [
                    for (final d in all)
                      if ((_status == null || d.status == _status) &&
                          (_milkType == null || d.milkType == _milkType) &&
                          (_slot == null || d.timeSlot == _slot) &&
                          (_deliveryBoyId == null ||
                              d.deliveryBoyId == _deliveryBoyId) &&
                          (_society == null ||
                              customers[d.customerId]?.societyName.trim() ==
                                  _society))
                        d,
                  ];

                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: OutlinedButton.icon(
                          onPressed: _pickDate,
                          icon: const Icon(Icons.event),
                          label: Text(_dateFormat.format(_date)),
                        ),
                      ),
                      _totalsCard(all),
                      const SizedBox(height: 8),
                      _filters(societies, boys),
                      const SizedBox(height: 4),
                      if (hiddenDeleted > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            '$hiddenDeleted '
                            '${hiddenDeleted == 1 ? 'entry' : 'entries'} of '
                            'deleted customers hidden.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(_error!,
                              style: TextStyle(color: theme.colorScheme.error)),
                        ),
                      Expanded(
                        child: shown.isEmpty
                            ? Center(
                                child: Text(all.isEmpty
                                    ? 'No deliveries for this day yet. Make '
                                        'sure customers have an assigned '
                                        'delivery boy.'
                                    : 'No deliveries match these filters.'),
                              )
                            : ListView.separated(
                                itemCount: shown.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (_, i) {
                                  final d = shown[i];
                                  final customer = customers[d.customerId]!;
                                  final color = _statusColor(context, d.status);
                                  return ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor:
                                          color.withValues(alpha: 0.15),
                                      child: Icon(Icons.local_drink_outlined,
                                          color: color),
                                    ),
                                    title: Text(customer.name),
                                    onTap: () => _openMarkSheet(
                                        d, customer.name, customer),
                                    subtitle: Text(
                                      '${customer.societyName} · '
                                      '${_milkLabel(d.milkType)} · ${d.timeSlot.label} · '
                                      '${d.quantityLitres} L'
                                      '${d.remark == null || d.remark!.isEmpty ? '' : '\n${d.remark}'}',
                                    ),
                                    isThreeLine: d.remark != null &&
                                        d.remark!.isNotEmpty,
                                    trailing: Text(_statusLabel(d.status),
                                        style: TextStyle(
                                            color: color,
                                            fontWeight: FontWeight.w600)),
                                  );
                                },
                              ),
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  /// Customer profiles for the listed rows. The same future is reused while
  /// the set of customer ids is unchanged, so marking a row doesn't reload
  /// every name (which briefly showed raw ids in place of names).
  Future<Map<String, CustomerModel>>? _lookup;
  Set<String> _lookupIds = const {};

  Future<Map<String, CustomerModel>> _customerLookup(
      List<DeliveryModel> deliveries) {
    final ids = {for (final d in deliveries) d.customerId};
    if (_lookup != null &&
        ids.length == _lookupIds.length &&
        ids.containsAll(_lookupIds)) {
      return _lookup!;
    }
    _lookupIds = ids;
    return _lookup = () async {
      final entries = await Future.wait([
        for (final id in ids) widget.firestoreService.getCustomer(id),
      ]);
      return {
        for (final c in entries)
          if (c != null) c.id: c,
      };
    }();
  }
}
