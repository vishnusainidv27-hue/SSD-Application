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
    this.planningService,
  }) : pricingService = pricingService ?? PricingService();

  final CustomerModel customer;
  final DateTime date;
  final AuthService authService;
  final FirestoreService firestoreService;
  final PricingService pricingService;

  /// Defaults to one built from the two services above.
  final DeliveryPlanningService? planningService;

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
final DateFormat _shortDate = DateFormat('EEE, dd MMM');

/// 1.0 → "1", 1.5 → "1.5".
String _fmtQty(double litres) => litres == litres.roundToDouble()
    ? litres.toStringAsFixed(0)
    : litres.toString();

String _lineLabel(DeliverySlot slot, MilkType milk) =>
    '${slot.label} ${_milkLabel(milk)}';

class _CustomerDayScreenState extends State<CustomerDayScreen> {
  late final DateTime _day = DateUtils.dateOnly(widget.date);
  late final bool _isFuture =
      _day.isAfter(DateUtils.dateOnly(DateTime.now()));

  late final DeliveryPlanningService _planning = widget.planningService ??
      DeliveryPlanningService(
        firestoreService: widget.firestoreService,
        pricingService: widget.pricingService,
      );

  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<DeliveryModel> _rows = const [];
  List<PlannedDelivery> _planned = const [];
  List<DeliveryExceptionModel> _exceptions = const [];
  List<SubscriptionModel> _subs = const [];

  DateTime get _today => DateUtils.dateOnly(DateTime.now());

  /// Future-day entries Admin added by hand (a line the plan doesn't have,
  /// e.g. an extra delivery or a milk type changed for that day).
  List<DeliveryModel> get _extras => [
        for (final r in _rows)
          if (!_planned
              .any((p) => p.milkType == r.milkType && p.slot == r.timeSlot))
            r,
      ];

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
        await _planning.generateDeliveries(
            from: _day, to: _day, customer: widget.customer);
      }
      // Read from the server, never the phone's saved copy: the delivery boy
      // may have marked this day since, and an edit writes the whole row.
      final rows =
          await widget.firestoreService.getDeliveries(widget.customer.id);
      final subs =
          await widget.firestoreService.getSubscriptions(widget.customer.id);
      final exceptions =
          await widget.firestoreService.getExceptions(widget.customer.id);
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
        _subs = subs;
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

  /// Runs one Admin change. [notice] (what changed, e.g. "Morning Cow 7 L →
  /// 6 L") is sent as a notification once the change is saved.
  Future<void> _run(Future<void> Function() action, String success,
      {String? notice}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      _snack(success);
      if (notice != null) _notifyChange(notice);
      await _load();
    } catch (_) {
      _snack('Could not save. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Tells the customer (always) and their delivery boy (today or later, when
  /// it changes their list) what Admin changed on this day. In-app
  /// notifications (bell icon); a failed send never undoes the change.
  void _notifyChange(String what) {
    final date = _shortDate.format(_day);
    final fs = widget.firestoreService;
    fs
        .notify(
          targetUserRef: widget.customer.id,
          type: 'deliveryChanged',
          message: 'SSD Farm updated your delivery for $date: $what.',
        )
        .catchError((_) {});
    final boy = widget.customer.assignedDeliveryBoyId;
    if (boy != null && !_day.isBefore(_today)) {
      fs
          .notify(
            targetUserRef: boy,
            type: 'deliveryChanged',
            message:
                '${widget.customer.name}: delivery for $date updated — $what.',
          )
          .catchError((_) {});
    }
  }

  /// The grade and rate [milk] is priced at on this day (the customer's grade
  /// for that milk if they take it, else Standard).
  Future<(String, double)> _rateFor(MilkType milk) async {
    final grade = _subs
            .where((s) => s.milkType == milk)
            .map((s) => s.grade)
            .firstOrNull ??
        PriceModel.defaultGrade;
    final prices = await widget.pricingService.pricesFor(milk, grade: grade);
    return (grade, PricingService.rateFor(prices, _day)?.ratePerLitre ?? 0);
  }

  static MilkType _other(MilkType t) =>
      t == MilkType.cow ? MilkType.buffalo : MilkType.cow;

  static String _q(double litres) => '${_fmtQty(litres)} L';

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Change')),
          ],
        ),
      ) ==
      true;

  /// Adds a delivery line for this day only (any day): milk, slot and
  /// quantity. Past days are saved as delivered, today and later as pending;
  /// the status can then be changed like any other entry.
  Future<void> _addDelivery() async {
    final line = await showDialog<_NewLine>(
      context: context,
      builder: (_) => const _AddDeliveryDialog(),
    );
    if (line == null || !mounted) return;
    final taken = _rows.any(
            (r) => r.milkType == line.milk && r.timeSlot == line.slot) ||
        (_isFuture &&
            _planned.any((p) => p.milkType == line.milk && p.slot == line.slot));
    final label = '${line.slot.label} ${_milkLabel(line.milk)}';
    if (taken) {
      _snack('This day already has $label — change its quantity instead.');
      return;
    }
    await _run(() async {
      final (grade, rate) = await _rateFor(line.milk);
      await widget.firestoreService.saveDelivery(DeliveryModel(
        customerId: widget.customer.id,
        date: _day,
        milkType: line.milk,
        grade: grade,
        quantityLitres: line.qty,
        rateApplied: rate,
        status: _day.isBefore(_today)
            ? DeliveryStatus.delivered
            : DeliveryStatus.pending,
        remark: 'Added by Admin',
        deliveryBoyId: widget.customer.assignedDeliveryBoyId,
        timeSlot: line.slot,
      ));
      await widget.pricingService.refreshBills(widget.customer.id, _day);
    }, 'Delivery added.', notice: '$label ${_q(line.qty)} added');
  }

  /// Takes an entry Admin added off this day (kept in Firestore, flagged
  /// removed — the same as every other removal).
  Future<void> _removeRow(DeliveryModel row) => _run(() async {
        await widget.firestoreService.saveDelivery(DeliveryModel(
          customerId: row.customerId,
          date: row.date,
          milkType: row.milkType,
          grade: row.grade,
          quantityLitres: 0,
          rateApplied: row.rateApplied,
          status: DeliveryStatus.skipped,
          remark: 'Removed by Admin',
          deliveryBoyId: row.deliveryBoyId,
          timeSlot: row.timeSlot,
          removed: true,
        ));
        await widget.pricingService.refreshBills(row.customerId, row.date);
      }, 'Entry removed.',
          notice: '${row.timeSlot.label} ${_milkLabel(row.milkType)} removed');

  /// Replaces [row]'s milk with the other milk for this day only: same slot,
  /// quantity and status, priced at the new milk's rate. The old entry is
  /// kept, flagged removed.
  Future<void> _changeRowMilk(DeliveryModel entry) async {
    final to = _other(entry.milkType);
    var row = entry;
    if (_rows.any((r) => r.milkType == to && r.timeSlot == row.timeSlot)) {
      _snack('This day already has ${row.timeSlot.label} ${_milkLabel(to)} — '
          'change its quantity instead.');
      return;
    }
    final restored = await _withQuantity(entry);
    if (restored == null || !mounted) return;
    row = restored;
    final skipped = row.status == DeliveryStatus.skipped;
    final from = _milkLabel(row.milkType);
    if (!await _confirm('Change milk for this day?',
        '${row.timeSlot.label}: $from → ${_milkLabel(to)} '
            '(${_q(row.quantityLitres)}), only on ${_shortDate.format(_day)}.')) {
      return;
    }
    await _run(() async {
      final (grade, rate) = await _rateFor(to);
      await widget.firestoreService.saveDelivery(DeliveryModel(
        customerId: row.customerId,
        date: row.date,
        milkType: to,
        grade: grade,
        // Still skipped: 0 L, but remembers the quantity for later.
        quantityLitres: skipped ? 0 : row.quantityLitres,
        quantityBeforeSkip: skipped ? row.quantityLitres : null,
        rateApplied: rate,
        status: row.status,
        remark: row.remark,
        deliveryBoyId: row.deliveryBoyId ?? widget.customer.assignedDeliveryBoyId,
        timeSlot: row.timeSlot,
      ));
      await widget.firestoreService.saveDelivery(DeliveryModel(
        customerId: row.customerId,
        date: row.date,
        milkType: row.milkType,
        grade: row.grade,
        quantityLitres: 0,
        rateApplied: row.rateApplied,
        status: DeliveryStatus.skipped,
        remark: 'Changed to ${_milkLabel(to)} by Admin',
        deliveryBoyId: row.deliveryBoyId,
        timeSlot: row.timeSlot,
        removed: true,
      ));
      await widget.pricingService.refreshBills(row.customerId, row.date);
    }, 'Changed to ${_milkLabel(to)}.',
        notice: '${row.timeSlot.label} milk changed from $from to '
            '${_milkLabel(to)} (${_q(row.quantityLitres)})');
  }

  // ------------------------------------------------ past / today: real entries

  /// [row] with its real quantity. A skipped row is stored with 0 L, so the
  /// quantity from before the skip (or the customer's plan) is put back; if
  /// neither is known, Admin is asked. Null if Admin cancels or it can't load.
  Future<DeliveryModel?> _withQuantity(DeliveryModel row) async {
    if (row.quantityLitres > 0) return row;
    double? qty;
    try {
      qty = await _planning.quantityToRestore(row);
    } catch (_) {
      _snack('Could not load the quantity. Check your connection and try '
          'again.');
      return null;
    }
    if (!mounted) return null;
    if (qty <= 0) qty = await askQuantity(context, 0);
    return qty == null ? null : row.withQuantity(qty);
  }

  Future<void> _markDelivered(DeliveryModel entry) async {
    final row = await _withQuantity(entry);
    if (row == null || !mounted) return;
    final qty = _q(row.quantityLitres);
    await _run(() => _setRow(row, status: DeliveryStatus.delivered),
        'Marked delivered ($qty).',
        notice: '${_lineLabel(row.timeSlot, row.milkType)} marked '
            'delivered ($qty)');
  }

  Future<void> _setPending(DeliveryModel entry) async {
    // No longer delivered: back to the planned quantity if the delivery boy
    // had given a different one.
    final row = await _withQuantity(entry.withQuantity(entry.originalLitres));
    if (row == null || !mounted) return;
    await _run(() => _setRow(row, status: DeliveryStatus.pending),
        'Set to pending (${_q(row.quantityLitres)}).',
        notice: '${_lineLabel(row.timeSlot, row.milkType)} set back '
            'to pending');
  }

  Future<void> _setRow(
    DeliveryModel row, {
    DeliveryStatus? status,
    double? quantity,
    String? remark,
  }) {
    final newStatus = status ?? row.status;
    final updated = DeliveryModel(
      customerId: row.customerId,
      date: row.date,
      milkType: row.milkType,
      grade: row.grade,
      quantityLitres: quantity ?? row.quantityLitres,
      // Skipping sets the quantity to 0: remember what it was, so undoing
      // the skip brings it back.
      quantityBeforeSkip: newStatus != DeliveryStatus.skipped
          ? null
          : row.quantityLitres > 0
              ? row.quantityLitres
              : row.quantityBeforeSkip,
      rateApplied: row.rateApplied,
      status: newStatus,
      remark: remark,
      deliveryBoyId: row.deliveryBoyId,
      timeSlot: row.timeSlot,
    );
    return widget.firestoreService.saveDelivery(updated).then((_) =>
        // The day's new value must show in the bill too: re-generate any
        // bill already made for this day's period (and the ones after it).
        widget.pricingService.refreshBills(row.customerId, row.date));
  }

  Future<void> _markNotDelivered(DeliveryModel entry) async {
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
    final row = await _withQuantity(entry.withQuantity(entry.originalLitres));
    if (row == null || !mounted) return;
    await _run(
      () => _setRow(row,
          status: DeliveryStatus.notDelivered, remark: reason),
      'Marked not delivered.',
      notice: '${_lineLabel(row.timeSlot, row.milkType)} marked not '
          'delivered ($reason)',
    );
  }

  Future<void> _changeRowQuantity(DeliveryModel row) async {
    final qty = await askQuantity(context, row.quantityLitres);
    if (qty == null || !mounted) return;
    await _run(() => _setRow(row, quantity: qty), 'Quantity updated.',
        notice: '${_lineLabel(row.timeSlot, row.milkType)} quantity '
            '${_q(row.quantityLitres)} → ${_q(qty)}');
  }

  Future<void> _skipRow(DeliveryModel row) => _run(
        () => _setRow(row.withQuantity(row.originalLitres),
            status: DeliveryStatus.skipped, quantity: 0),
        'Skipped.',
        notice: '${_lineLabel(row.timeSlot, row.milkType)} — no delivery',
      );

  // ----------------------------------------------- future: planned deliveries

  /// Applies this day's exceptions to any entry already made for it (e.g. by
  /// Admin opening Delivery tracking for that date), so the delivery list
  /// always matches the plan. Entries Admin corrected by hand are kept.
  Future<void> _syncDay() => _planning.syncDeliveries(
      from: _day, to: _day, customer: widget.customer);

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
      }, 'Skipped for this day.',
          notice: '${_lineLabel(p.slot, p.milkType)} — no delivery');

  Future<void> _futureChangeQuantity(PlannedDelivery p) async {
    final qty = await askQuantity(context, p.quantityLitres);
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
    }, 'Quantity changed for this day.',
        notice: '${_lineLabel(p.slot, p.milkType)} quantity '
            '${_q(p.quantityLitres)} → ${_q(qty)}');
  }

  /// This day's own (single-day) skip or quantity change for one line.
  /// Customer requests that run "from this day onward" are not included —
  /// those are managed in the approval queue.
  List<DeliveryExceptionModel> _dayChangesFor(PlannedDelivery p) => [
        for (final e in _exceptions)
          if (e.date == _day &&
              e.appliesFrom == ExceptionScope.single &&
              (e.milkType == null || e.milkType == p.milkType) &&
              (e.slot == null || e.slot == p.slot))
            e,
      ];

  /// Removes the skip or quantity change this day has for one line, so the
  /// planned delivery comes back.
  Future<void> _futureRemoveChange(PlannedDelivery p) => _run(() async {
        for (final e in _dayChangesFor(p)) {
          await widget.firestoreService.deleteException(e.id);
        }
        await _syncDay();
      }, 'Change removed.',
          notice: '${_lineLabel(p.slot, p.milkType)} back to the usual plan');

  /// Future day: the planned line is skipped for this day and the other milk
  /// is added in its place (same slot and quantity).
  Future<void> _futureChangeMilk(PlannedDelivery p) async {
    final to = _other(p.milkType);
    if (_planned.any((x) => x.milkType == to && x.slot == p.slot) ||
        _rows.any((r) => r.milkType == to && r.timeSlot == p.slot)) {
      _snack('This day already has ${_lineLabel(p.slot, to)} — '
          'change its quantity instead.');
      return;
    }
    final from = _milkLabel(p.milkType);
    if (!await _confirm('Change milk for this day?',
        '${p.slot.label}: $from → ${_milkLabel(to)} '
            '(${_q(p.quantityLitres)}), only on ${_shortDate.format(_day)}.')) {
      return;
    }
    await _run(() async {
      final uid = widget.authService.currentUserId;
      await widget.firestoreService.saveExceptions([
        DeliveryExceptionModel(
          customerId: widget.customer.id,
          date: _day,
          type: ExceptionType.skip,
          milkType: p.milkType,
          slot: p.slot,
          approvedBy: uid,
          note: 'Changed to ${_milkLabel(to)} by Admin',
        ),
      ]);
      final (grade, rate) = await _rateFor(to);
      await widget.firestoreService.saveDelivery(DeliveryModel(
        customerId: widget.customer.id,
        date: _day,
        milkType: to,
        grade: grade,
        quantityLitres: p.quantityLitres,
        rateApplied: rate,
        status: DeliveryStatus.pending,
        remark: 'Changed from $from by Admin',
        deliveryBoyId: widget.customer.assignedDeliveryBoyId,
        timeSlot: p.slot,
      ));
      await _syncDay();
    }, 'Changed to ${_milkLabel(to)}.',
        notice: '${p.slot.label} milk changed from $from to '
            '${_milkLabel(to)} (${_q(p.quantityLitres)})');
  }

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
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _addDelivery,
                      icon: const Icon(Icons.add),
                      label: const Text('Add a delivery for this day'),
                    ),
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
                () => _markDelivered(r)),
            _Action('Mark not delivered…', Icons.cancel_outlined,
                () => _markNotDelivered(r)),
            _Action('Change quantity…', Icons.local_drink_outlined,
                () => _changeRowQuantity(r)),
            _Action('Change milk to ${_milkLabel(_other(r.milkType))}…',
                Icons.swap_horiz, () => _changeRowMilk(r)),
            _Action('Skip this line', Icons.block, () => _skipRow(r)),
            _Action('Set to pending', Icons.schedule,
                () => _setPending(r)),
            _Action('Remove this entry', Icons.delete_outline,
                () => _removeRow(r)),
          ],
        ),
    ];
  }

  List<Widget> _futureBody(ThemeData theme) {
    final extras = _extras;
    if (_planned.isEmpty && extras.isEmpty) {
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
                  '${_dayChangesFor(p).isEmpty ? ' Skipped until changed: remove it under Upcoming changes on the calendar, or set a quantity for this day.' : ''}'
              : '${p.quantityLitres} L · planned',
          status: p.skipped ? 'Skipped' : 'Planned',
          statusColor: p.skipped
              ? theme.colorScheme.outline
              : theme.colorScheme.primary,
          actions: [
            _Action(
                p.skipped
                    ? 'Deliver this day: set quantity…'
                    : 'Change quantity…',
                Icons.local_drink_outlined,
                () => _futureChangeQuantity(p)),
            if (!p.skipped) ...[
              _Action('Change milk to ${_milkLabel(_other(p.milkType))}…',
                  Icons.swap_horiz, () => _futureChangeMilk(p)),
              _Action('Skip this line', Icons.block, () => _futureSkip(p)),
            ],
            if (_dayChangesFor(p).isNotEmpty)
              _Action(p.skipped ? 'Remove skip' : 'Undo change for this day',
                  Icons.undo, () => _futureRemoveChange(p)),
          ],
        ),
      for (final r in extras)
        _rowCard(
          theme,
          title: '${r.timeSlot.label} · ${_milkLabel(r.milkType)}',
          subtitle: '${r.quantityLitres} L · added for this day'
              '${r.remark == null || r.remark!.isEmpty ? '' : '\n${r.remark}'}',
          status: 'Added',
          statusColor: theme.colorScheme.primary,
          actions: [
            _Action('Change quantity…', Icons.local_drink_outlined,
                () => _changeRowQuantity(r)),
            _Action('Remove this entry', Icons.delete_outline,
                () => _removeRow(r)),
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

/// A delivery line Admin adds for one day.
class _NewLine {
  const _NewLine(this.milk, this.slot, this.qty);
  final MilkType milk;
  final DeliverySlot slot;
  final double qty;
}

class _AddDeliveryDialog extends StatefulWidget {
  const _AddDeliveryDialog();

  @override
  State<_AddDeliveryDialog> createState() => _AddDeliveryDialogState();
}

class _AddDeliveryDialogState extends State<_AddDeliveryDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController(text: '1');
  MilkType _milk = MilkType.cow;
  DeliverySlot _slot = DeliverySlot.morning;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context)
        .pop(_NewLine(_milk, _slot, double.parse(_controller.text.trim())));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a delivery'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<MilkType>(
              segments: [
                for (final t in MilkType.values)
                  ButtonSegment(value: t, label: Text(_milkLabel(t))),
              ],
              selected: {_milk},
              onSelectionChanged: (s) => setState(() => _milk = s.first),
            ),
            const SizedBox(height: 12),
            SegmentedButton<DeliverySlot>(
              segments: [
                for (final s in DeliverySlot.values)
                  ButtonSegment(value: s, label: Text(s.label)),
              ],
              selected: {_slot},
              onSelectionChanged: (s) => setState(() => _slot = s.first),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Quantity (litres)',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final q = double.tryParse(v?.trim() ?? '');
                return (q == null || q <= 0) ? 'Enter a quantity above 0' : null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}

/// Asks Admin for a quantity in litres (above 0). Null if cancelled.
Future<double?> askQuantity(BuildContext context, double current) {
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
      TextEditingController(
          text: widget.current > 0 ? widget.current.toString() : '');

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
