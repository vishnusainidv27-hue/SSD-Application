import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

import 'approval_queue_screen.dart';
import 'customer_day_screen.dart';
import 'delivery_exception_screen.dart';

/// Which day a request is looked up by.
enum _DayKind {
  delivery('Delivery day'),
  handled('Asked / answered');

  const _DayKind(this.label);
  final String label;
}

/// Approval queue → History: every request for one day, past or upcoming, with
/// a status filter. Admin can modify any of them (Requirements §4.7).
///
/// "Delivery day" lists what applies to that day's milk, open-ended requests
/// included. "Asked / answered" lists what was asked for, answered or modified
/// on that day, including shift changes (view only).
class RequestHistoryView extends StatefulWidget {
  const RequestHistoryView({
    super.key,
    required this.authService,
    required this.firestoreService,
    this.planningService,
  });

  final AuthService authService;
  final FirestoreService firestoreService;

  /// Only for tests.
  final DeliveryPlanningService? planningService;

  @override
  State<RequestHistoryView> createState() => _RequestHistoryViewState();
}

typedef _Data = ({
  List<List<DeliveryExceptionModel>> requests,
  List<ShiftRequestModel> shifts,
  Map<String, CustomerModel?> customers,
});

final DateFormat _dayFormat = DateFormat('EEE, dd-MMM-yyyy');
final DateFormat _timeFormat = DateFormat('dd-MMM, h:mm a');

class _RequestHistoryViewState extends State<RequestHistoryView>
    with AutomaticKeepAliveClientMixin {
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  _DayKind _kind = _DayKind.delivery;

  /// Null = all.
  ExceptionStatus? _status;
  bool _busy = false;
  late Future<_Data> _data = _load();

  /// The Approval queue's tabs: coming back to this one reloads it, so an
  /// answer just given on the Pending tab shows.
  TabController? _tabs;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tabs = DefaultTabController.maybeOf(context);
    if (tabs == _tabs) return;
    _tabs?.removeListener(_onTab);
    _tabs = tabs?..addListener(_onTab);
  }

  @override
  void dispose() {
    _tabs?.removeListener(_onTab);
    super.dispose();
  }

  void _onTab() {
    if (mounted && !_tabs!.indexIsChanging && _tabs!.index == 1) _reload();
  }

  Future<_Data> _load() async {
    final fs = widget.firestoreService;
    final byDelivery = _kind == _DayKind.delivery;
    final requests = byDelivery
        ? await fs.getRequestsForDay(_day)
        : await fs.getRequestsHandledOn(_day);
    final shifts = byDelivery
        ? const <ShiftRequestModel>[]
        : await fs.getShiftRequestsHandledOn(_day);
    final ids = {
      for (final g in requests) g.first.customerId,
      for (final s in shifts) s.customerId,
    }.toList();
    final customers = await Future.wait(ids.map(fs.getCustomer));
    return (
      requests: requests,
      shifts: shifts,
      customers: Map.fromIterables(ids, customers),
    );
  }

  void _reload() {
    setState(() {
      _data = _load();
    });
  }

  void _setDay(DateTime day) {
    _day = DateUtils.dateOnly(day);
    _reload();
  }

  Future<void> _pickDay() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year + 2, today.month, today.day),
    );
    if (picked != null && mounted) _setDay(picked);
  }

  /// Saves one change, brings the delivery list in line, and reloads.
  Future<void> _run(
      String customerId, Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    String message = done;
    try {
      await action();
      // Best effort: the change itself is saved.
      try {
        await (widget.planningService ??
                DeliveryPlanningService(
                  firestoreService: widget.firestoreService,
                  pricingService: PricingService(),
                ))
            .refreshCustomer(customerId);
      } catch (_) {}
    } catch (_) {
      message = 'Could not save. Check your connection and try again.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    setState(() {
      _busy = false;
      _data = _load();
    });
  }

  String get _uid => widget.authService.currentUserId ?? '';

  /// Which days a modification touches, in words.
  String _reach(List<DeliveryExceptionModel> group) {
    final today = DateUtils.dateOnly(DateTime.now());
    final e = group.first;
    final startsEarlier = e.date.isBefore(today);
    final reachesToday = e.appliesFrom == ExceptionScope.onward
        ? e.endDate == null
        : !group.last.date.isBefore(today);
    final days = startsEarlier && reachesToday
        ? 'Applies from today. Earlier days stay as they were.'
        : requestDates(group);
    return '$days\nDeliveries already marked are not changed.';
  }

  Future<void> _answer(List<DeliveryExceptionModel> group, bool approve) async {
    String? note;
    if (!approve) {
      note = await showDialog<String>(
          context: context, builder: (_) => const RejectNoteDialog());
      if (note == null) return;
    }
    await _run(
      group.first.customerId,
      () => widget.firestoreService.respondToRequests(
          requests: group, approve: approve, adminUid: _uid, note: note),
      approve ? 'Request approved.' : 'Request rejected.',
    );
  }

  Future<void> _cancelApproved(List<DeliveryExceptionModel> group) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => RejectNoteDialog(
        title: 'Cancel this approval?',
        body: '${describeRequest(group.first)}\n${_reach(group)}',
        action: 'Cancel approval',
      ),
    );
    if (note == null) return;
    await _run(
      group.first.customerId,
      () => widget.firestoreService
          .cancelApprovedRequests(group: group, adminUid: _uid, note: note),
      'Approval cancelled.',
    );
  }

  Future<void> _changeQuantity(List<DeliveryExceptionModel> group) async {
    final litres = await askQuantity(context, group.first.requestedQty ?? 0);
    if (litres == null || litres == group.first.requestedQty) return;
    await _run(
      group.first.customerId,
      () => widget.firestoreService
          .changeApprovedQuantity(group: group, litres: litres, adminUid: _uid),
      'Quantity changed.',
    );
  }

  Future<void> _approveRejected(List<DeliveryExceptionModel> group) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approve this request?'),
        content: Text('${describeRequest(group.first)}\n${_reach(group)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Back')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Approve')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(
      group.first.customerId,
      () => widget.firestoreService
          .approveRejectedRequests(group: group, adminUid: _uid),
      'Request approved.',
    );
  }

  Future<void> _openCalendar(CustomerModel customer) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DeliveryExceptionScreen(
        customer: customer,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
    ));
    if (mounted) _reload();
  }

  static String _statusLabel(ExceptionStatus s) => switch (s) {
        ExceptionStatus.pending => 'Pending',
        ExceptionStatus.approved => 'Approved',
        ExceptionStatus.rejected => 'Rejected',
      };

  static Color _statusColor(ColorScheme scheme, ExceptionStatus s) =>
      switch (s) {
        ExceptionStatus.pending => scheme.primary,
        ExceptionStatus.approved => scheme.tertiary,
        ExceptionStatus.rejected => scheme.error,
      };

  static String? _times(DateTime? asked, DateTime? answered) {
    final parts = [
      if (asked != null) 'Asked ${_timeFormat.format(asked)}',
      if (answered != null) 'answered ${_timeFormat.format(answered)}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  Widget _card({
    required CustomerModel? customer,
    required ExceptionStatus status,
    required List<String?> lines,
    List<Widget> actions = const [],
  }) {
    final theme = Theme.of(context);
    final color = _statusColor(theme.colorScheme, status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(customer?.name ?? 'Deleted customer',
                    style: theme.textTheme.titleMedium),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(_statusLabel(status),
                  style: theme.textTheme.labelLarge?.copyWith(color: color)),
            ]),
            for (final line in lines)
              if (line != null && line.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(line),
                ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: actions),
            ],
          ],
        ),
      ),
    );
  }

  Widget _requestCard(
      List<DeliveryExceptionModel> group, CustomerModel? customer) {
    final e = group.first;
    final ended = e.endDate != null &&
        e.endDate!.isBefore(DateUtils.dateOnly(DateTime.now()));
    VoidCallback? on(VoidCallback f) => _busy ? null : f;
    return _card(
      customer: customer,
      status: e.status,
      lines: [
        requestDates(group),
        describeRequest(e),
        e.isAdminMade ? 'Set by Admin' : null,
        _times(e.createdAt, e.answeredAt),
        e.note == null || e.note!.isEmpty ? null : 'Note: ${e.note}',
      ],
      actions: [
        if (e.status == ExceptionStatus.pending) ...[
          FilledButton(
              onPressed: on(() => _answer(group, true)),
              child: const Text('Approve')),
          OutlinedButton(
              onPressed: on(() => _answer(group, false)),
              child: const Text('Reject')),
        ],
        if (e.status == ExceptionStatus.approved && !ended) ...[
          if (e.type == ExceptionType.quantityChange && !e.isResume)
            OutlinedButton(
                onPressed: on(() => _changeQuantity(group)),
                child: const Text('Change quantity')),
          OutlinedButton(
              onPressed: on(() => _cancelApproved(group)),
              child: const Text('Cancel approval')),
        ],
        if (e.status == ExceptionStatus.rejected)
          OutlinedButton(
              onPressed: on(() => _approveRejected(group)),
              child: const Text('Approve instead')),
        if (customer != null)
          TextButton(
              onPressed: on(() => _openCalendar(customer)),
              child: const Text('Open calendar')),
      ],
    );
  }

  Widget _shiftCard(ShiftRequestModel s, CustomerModel? customer) => _card(
        customer: customer,
        status: _shiftStatus(s),
        lines: [
          'Shift change: ${s.fromShift.label} → ${s.toShift.label}',
          _times(s.createdAt, s.answeredAt),
          s.note == null || s.note!.isEmpty ? null : 'Note: ${s.note}',
        ],
      );

  static ExceptionStatus _shiftStatus(ShiftRequestModel s) =>
      ExceptionStatus.values.byName(s.status.name);

  Widget _filters() {
    final isToday = DateUtils.isSameDay(_day, DateTime.now());
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            IconButton(
              tooltip: 'Previous day',
              icon: const Icon(Icons.chevron_left),
              onPressed: () =>
                  _setDay(DateTime(_day.year, _day.month, _day.day - 1)),
            ),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickDay,
                icon: const Icon(Icons.event),
                label: Text('${isToday ? 'Today, ' : ''}'
                    '${(isToday ? DateFormat('dd-MMM-yyyy') : _dayFormat).format(_day)}'),
              ),
            ),
            IconButton(
              tooltip: 'Next day',
              icon: const Icon(Icons.chevron_right),
              onPressed: () =>
                  _setDay(DateTime(_day.year, _day.month, _day.day + 1)),
            ),
          ]),
          const SizedBox(height: AppSpacing.sm),
          SegmentedButton<_DayKind>(
            showSelectedIcon: false,
            segments: [
              for (final k in _DayKind.values)
                ButtonSegment(value: k, label: Text(k.label)),
            ],
            selected: {_kind},
            onSelectionChanged: (k) {
              _kind = k.first;
              _reload();
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(spacing: AppSpacing.sm, children: [
            for (final s in [null, ...ExceptionStatus.values])
              ChoiceChip(
                showCheckmark: false,
                label: Text(s == null ? 'All' : _statusLabel(s)),
                selected: _status == s,
                onSelected: (_) => setState(() => _status = s),
              ),
          ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<_Data>(
      future: _data,
      builder: (context, snap) {
        final List<Widget> items;
        if (snap.connectionState != ConnectionState.done) {
          items = const [
            Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: Center(child: CircularProgressIndicator()),
            ),
          ];
        } else if (snap.hasError) {
          items = const [
            EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load requests. Check your connection.',
            ),
          ];
        } else {
          final data = snap.data!;
          bool shown(ExceptionStatus s) => _status == null || _status == s;
          items = [
            for (final s in data.shifts)
              if (shown(_shiftStatus(s)))
                _shiftCard(s, data.customers[s.customerId]),
            for (final g in data.requests)
              if (shown(g.first.status))
                _requestCard(g, data.customers[g.first.customerId]),
          ];
          if (items.isEmpty) {
            items.add(EmptyState(
              icon: Icons.history,
              message: _status == null
                  ? 'No requests for this day.'
                  : 'No ${_statusLabel(_status!).toLowerCase()} requests for '
                      'this day.',
            ));
          }
        }
        return RefreshIndicator(
          onRefresh: () async {
            _reload();
            await _data.then((_) {}, onError: (_) {});
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            children: [
              _filters(),
              for (final w in items)
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                  child: w,
                ),
            ],
          ),
        );
      },
    );
  }
}
