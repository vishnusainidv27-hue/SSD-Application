import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// One customer's day, opened by tapping a date on the delivery calendar.
///
/// Past and today: shows the actual delivery entries for that day (slot, milk,
/// quantity, rate, status) and lets Admin correct them — mark delivered or not
/// delivered (with a reason), change the quantity, skip the line, or set it
/// back to pending. Entries are created first if they don't exist yet.
///
/// Future: shows the planned deliveries for that day and lets Admin skip a line
/// or change its quantity, saved as exceptions for that milk and slot (and
/// applied to any entry already generated for that day).
class CustomerDayScreen extends StatefulWidget {
  CustomerDayScreen({
    super.key,
    required this.customer,
    required this.date,
    required this.authService,
    required this.firestoreService,
    PricingService? pricingService,
  }) : pricingService = pricingService ?? PricingService();

  final CustomerModel customer;
  final DateTime date;
  final AuthService authService;
  final FirestoreService firestoreService;
  final PricingService pricingService;

  @override
  State<CustomerDayScreen> createState() => _CustomerDayScreenState();
}

const _reasons = [
  'Customer not home',
  'Gate locked',
  'Customer refused',
  'Other',
];

String _milkLabel(MilkType t) => t == MilkType.cow ? 'Cow' : 'Buffalo';

final DateFormat _dayFormat = DateFormat('EEEE, dd MMM yyyy');

class _CustomerDayScreenState extends State<CustomerDayScreen> {
  late final DateTime _day = DateUtils.dateOnly(widget.date);
  late final bool _isFuture =
      _day.isAfter(DateUtils.dateOnly(DateTime.now()));

  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<DeliveryModel> _rows = const [];
  List<PlannedDelivery> _planned = const [];
  List<DeliveryExceptionModel> _exceptions = const [];

  @override
  void initState() {
    super.initState();
    _load(ensureEntries: !_isFuture);
  }

  Future<void> _load({bool ensureEntries = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (ensureEntries) {
        // Creates this day's entries from the subscription if they're missing
        // (idempotent — existing entries and marks are never overwritten).
        await DeliveryPlanningService(
          firestoreService: widget.firestoreService,
          pricingService: widget.pricingService,
        ).generateDeliveries(from: _day, to: _day, customer: widget.customer);
      }
      final rows = await widget.firestoreService
          .watchDeliveries(widget.customer.id)
          .first;
      final subs =
          await widget.firestoreService.getSubscriptions(widget.customer.id);
      final exceptions = await widget.firestoreService
          .watchExceptions(widget.customer.id)
          .first;
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final r in rows)
            if (r.date == _day) r,
        ]..sort(_bySlotThenMilk);
        _planned = plannedDeliveriesForDate(
          subscriptions: subs,
          exceptions: exceptions,
          date: _day,
        );
        _exceptions = exceptions;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load this day. Check your connection and try again.';
      });
    }
  }

  static int _bySlotThenMilk(DeliveryModel a, DeliveryModel b) {
    final bySlot = a.timeSlot.index.compareTo(b.timeSlot.index);
    return bySlot != 0 ? bySlot : a.milkType.index.compareTo(b.milkType.index);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      _snack(success);
      await _load();
    } catch (_) {
      _snack('Could not save. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------ past / today: real entries

  Future<void> _setRow(
    DeliveryModel row, {
    DeliveryStatus? status,
    double? quantity,
    String? remark,
  }) {
    final updated = DeliveryModel(
      customerId: row.customerId,
      date: row.date,
      milkType: row.milkType,
      grade: row.grade,
      quantityLitres: quantity ?? row.quantityLitres,
      rateApplied: row.rateApplied,
      status: status ?? row.status,
      remark: remark,
      deliveryBoyId: row.deliveryBoyId,
      timeSlot: row.timeSlot,
    );
    return widget.firestoreService.saveDelivery(updated).then((_) =>
        // The day's new value must show in the bill too: re-generate any
        // bill already made for this day's period (and the ones after it).
        widget.pricingService.refreshBills(row.customerId, row.date));
  }

  Future<void> _markNotDelivered(DeliveryModel row) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Reason'),
        children: [
          for (final r in _reasons)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(r),
              child: Text(r),
            ),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    await _run(
      () => _setRow(row,
          status: DeliveryStatus.notDelivered, remark: reason),
      'Marked not delivered.',
    );
  }

  Future<void> _changeRowQuantity(DeliveryModel row) async {
    final qty = await _askQuantity(context, row.quantityLitres);
    if (qty == null || !mounted) return;
    await _run(() => _setRow(row, quantity: qty), 'Quantity updated.');
  }

  Future<void> _skipRow(DeliveryModel row) => _run(
        () => _setRow(row, status: DeliveryStatus.skipped, quantity: 0),
        'Skipped.',
      );

  // ----------------------------------------------- future: planned deliveries

  /// Applies this day's exceptions to any entry already made for it (e.g. by
  /// Admin opening Delivery tracking for that date), so the delivery list
  /// always matches the plan. Entries Admin corrected by hand are kept.
  Future<void> _syncDay() => DeliveryPlanningService(
        firestoreService: widget.firestoreService,
        pricingService: widget.pricingService,
      ).syncDeliveries(from: _day, to: _day, customer: widget.customer);

  Future<void> _futureSkip(PlannedDelivery p) => _run(() async {
        final uid = widget.authService.currentUserId;
        await widget.firestoreService.saveExceptions([
          DeliveryExceptionModel(
            customerId: widget.customer.id,
            date: _day,
            type: ExceptionType.skip,
            milkType: p.milkType,
            slot: p.slot,
            approvedBy: uid,
          ),
        ]);
        await _syncDay();
      }, 'Skipped for this day.');

  Future<void> _futureChangeQuantity(PlannedDelivery p) async {
    final qty = await _askQuantity(context, p.quantityLitres);
    if (qty == null || !mounted) return;
    await _run(() async {
      final uid = widget.authService.currentUserId;
      await widget.firestoreService.saveExceptions([
        DeliveryExceptionModel(
          customerId: widget.customer.id,
          date: _day,
          type: ExceptionType.quantityChange,
          milkType: p.milkType,
          slot: p.slot,
          requestedQty: qty,
          approvedBy: uid,
        ),
      ]);
      await _syncDay();
    }, 'Quantity changed for this day.');
  }

  /// Removes the skip or quantity change this day has for one line, so the
  /// planned delivery comes back.
  Future<void> _futureRemoveChange(PlannedDelivery p) => _run(() async {
        final mine = [
          for (final e in _exceptions)
            if (e.date == _day &&
                e.type ==
                    (p.skipped
                        ? ExceptionType.skip
                        : ExceptionType.quantityChange) &&
                (e.milkType == null || e.milkType == p.milkType) &&
                (e.slot == null || e.slot == p.slot))
              e,
        ];
        for (final e in mine) {
          await widget.firestoreService.deleteException(e.id);
        }
        await _syncDay();
      }, 'Change removed.');

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_dayFormat.format(_day)),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => _load(),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.error)),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Text(
                      '${widget.customer.name} · '
                      '${_isFuture ? 'upcoming — changes are planned' : 'past or today — entries can be corrected'}',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    if (_isFuture) ..._futureBody(theme) else ..._pastBody(theme),
                  ],
                ),
    );
  }

  List<Widget> _pastBody(ThemeData theme) {
    if (_rows.isEmpty) {
      return [
        Text(
          'No delivery entries for this day. Entries are created from the '
          "customer's subscription when a delivery boy is assigned to them.",
          style: theme.textTheme.bodyMedium,
        ),
      ];
    }
    return [
      for (final r in _rows)
        _rowCard(
          theme,
          title: '${r.timeSlot.label} · ${_milkLabel(r.milkType)}',
          subtitle: '${r.quantityLitres} L · '
              'rate ₹${r.rateApplied.toStringAsFixed(0)} · '
              'amount ₹${r.amount.toStringAsFixed(2)}'
              '${r.remark == null || r.remark!.isEmpty ? '' : '\n${r.remark}'}',
          status: _statusText(r.status),
          statusColor: _statusColor(theme, r.status),
          actions: [
            _Action('Mark delivered', Icons.check_circle_outline,
                () => _run(() => _setRow(r, status: DeliveryStatus.delivered, remark: null),
                    'Marked delivered.')),
            _Action('Mark not delivered…', Icons.cancel_outlined,
                () => _markNotDelivered(r)),
            _Action('Change quantity…', Icons.local_drink_outlined,
                () => _changeRowQuantity(r)),
            _Action('Skip this line', Icons.block, () => _skipRow(r)),
            _Action('Set to pending', Icons.schedule,
                () => _run(() => _setRow(r, status: DeliveryStatus.pending, remark: null),
                    'Set to pending.')),
          ],
        ),
    ];
  }

  List<Widget> _futureBody(ThemeData theme) {
    if (_planned.isEmpty) {
      return [
        Text('Nothing is scheduled for this day.',
            style: theme.textTheme.bodyMedium),
      ];
    }
    return [
      for (final p in _planned)
        _rowCard(
          theme,
          title: '${p.slot.label} · ${_milkLabel(p.milkType)}',
          subtitle: p.skipped
              ? 'No delivery planned for this line.'
              : '${p.quantityLitres} L · planned',
          status: p.skipped ? 'Skipped' : 'Planned',
          statusColor: p.skipped
              ? theme.colorScheme.outline
              : theme.colorScheme.primary,
          actions: [
            if (!p.skipped) ...[
              _Action('Skip this line', Icons.block, () => _futureSkip(p)),
              _Action('Change quantity…', Icons.local_drink_outlined,
                  () => _futureChangeQuantity(p)),
            ] else
              _Action('Remove skip', Icons.undo, () => _futureRemoveChange(p)),
          ],
        ),
    ];
  }

  Widget _rowCard(
    ThemeData theme, {
    required String title,
    required String subtitle,
    required String status,
    required Color statusColor,
    required List<_Action> actions,
  }) {
    return Card(
      child: ListTile(
        title: Text(title, style: theme.textTheme.titleSmall),
        subtitle: Text(subtitle),
        isThreeLine: subtitle.contains('\n'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(
              label: Text(status),
              visualDensity: VisualDensity.compact,
              labelStyle: TextStyle(color: statusColor, fontWeight: FontWeight.w600),
              side: BorderSide(color: statusColor),
              backgroundColor: Colors.transparent,
            ),
            PopupMenuButton<int>(
              enabled: !_busy,
              onSelected: (i) => actions[i].onTap(),
              itemBuilder: (_) => [
                for (var i = 0; i < actions.length; i++)
                  PopupMenuItem<int>(
                    value: i,
                    child: Row(children: [
                      Icon(actions[i].icon, size: 18),
                      const SizedBox(width: 8),
                      Text(actions[i].label),
                    ]),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _statusText(DeliveryStatus s) => switch (s) {
        DeliveryStatus.pending => 'Pending',
        DeliveryStatus.delivered => 'Delivered',
        DeliveryStatus.notDelivered => 'Not delivered',
        DeliveryStatus.skipped => 'Skipped',
      };

  static Color _statusColor(ThemeData theme, DeliveryStatus s) => switch (s) {
        DeliveryStatus.pending => theme.colorScheme.primary,
        DeliveryStatus.delivered => theme.colorScheme.tertiary,
        DeliveryStatus.notDelivered => theme.colorScheme.error,
        DeliveryStatus.skipped => theme.colorScheme.outline,
      };
}

class _Action {
  const _Action(this.label, this.icon, this.onTap);

  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

Future<double?> _askQuantity(BuildContext context, double current) {
  return showDialog<double>(
    context: context,
    builder: (_) => _QuantityEntryDialog(current: current),
  );
}

class _QuantityEntryDialog extends StatefulWidget {
  const _QuantityEntryDialog({required this.current});

  final double current;

  @override
  State<_QuantityEntryDialog> createState() => _QuantityEntryDialogState();
}

class _QuantityEntryDialogState extends State<_QuantityEntryDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _controller =
      TextEditingController(text: widget.current.toString());

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(double.parse(_controller.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Quantity (litres)'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(border: OutlineInputBorder()),
          validator: (v) {
            final q = double.tryParse(v?.trim() ?? '');
            return (q == null || q <= 0) ? 'Enter a quantity above 0' : null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
