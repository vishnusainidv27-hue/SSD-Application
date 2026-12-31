import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Customer's skip / change-quantity request flow, plus the status and history
/// of everything they've asked for so far (Requirements §5.5). Either kind can
/// be for one day, several days in a row, or until the customer changes it,
/// from today on. A request always needs Admin's approval before it takes
/// effect: the old plan stays in force until then (see
/// [plannedDeliveriesForDate]).
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({
    super.key,
    required this.customerId,
    required this.firestoreService,
  });

  final String customerId;
  final FirestoreService firestoreService;

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

final DateFormat _dateFormat = DateFormat('EEE, dd-MMM-yyyy');

String _milkLabel(MilkType t) => t == MilkType.cow ? 'Cow' : 'Buffalo';
String _qtyLabel(double l) => l < 1 ? '${(l * 1000).round()} ml' : '$l L';

String _statusLabel(ExceptionStatus s) => switch (s) {
      ExceptionStatus.pending => 'Pending admin approval',
      ExceptionStatus.approved => 'Approved',
      ExceptionStatus.rejected => 'Rejected',
    };

Color _statusColor(BuildContext context, ExceptionStatus s) {
  final scheme = Theme.of(context).colorScheme;
  return switch (s) {
    ExceptionStatus.pending => scheme.primary,
    ExceptionStatus.approved => scheme.tertiary,
    ExceptionStatus.rejected => scheme.error,
  };
}

class _RequestsScreenState extends State<RequestsScreen> {
  late final Stream<List<DeliveryExceptionModel>> _requests =
      widget.firestoreService.watchExceptions(widget.customerId);

  /// New request, or (with [editing]) change a request Admin hasn't
  /// answered yet: the old one is withdrawn and the edited one sent.
  Future<void> _openForm({List<DeliveryExceptionModel>? editing}) async {
    final List<SubscriptionModel> subs;
    final List<DeliveryModel> deliveries;
    try {
      subs = await widget.firestoreService.getSubscriptions(widget.customerId);
      deliveries =
          await widget.firestoreService.getDeliveries(widget.customerId);
    } catch (_) {
      _snack('Could not load your delivery plan. Check your connection.');
      return;
    }
    if (!mounted) return;
    if (subs.isEmpty) {
      _snack('No milk subscription on file — contact Admin.');
      return;
    }
    final requests = await showDialog<List<DeliveryExceptionModel>>(
      context: context,
      builder: (_) => _RequestFormDialog(
        customerId: widget.customerId,
        milkTypes: {for (final s in subs) s.milkType}.toList(),
        deliveries: deliveries,
        initial: editing,
      ),
    );
    if (requests == null || requests.isEmpty || !mounted) return;
    try {
      if (editing == null) {
        await widget.firestoreService.submitRequests(requests);
      } else {
        await widget.firestoreService.replaceRequests(editing, requests);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(editing == null
              ? 'Request sent — waiting for Admin approval.'
              : 'Request updated — waiting for Admin approval.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(editing == null
              ? 'Could not send your request. Check your connection.'
              : 'Could not update it. Admin may have already answered it.')));
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Ends an open-ended skip: the customer picks the first day they want milk
  /// again. A request like any other, so Admin approves it.
  Future<void> _startAgain(DeliveryExceptionModel skip) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final first = skip.date.isAfter(today) ? skip.date : today;
    final picked = await showDatePicker(
      context: context,
      initialDate: first.isAfter(tomorrow) ? first : tomorrow,
      firstDate: first,
      lastDate: DateTime(first.year + 1, first.month, first.day),
      helpText: 'First day you want milk again',
    );
    if (picked == null || !mounted) return;
    try {
      await widget.firestoreService.submitRequests([
        DeliveryExceptionModel(
          customerId: widget.customerId,
          date: picked,
          type: ExceptionType.quantityChange,
          milkType: skip.milkType,
          slot: skip.slot,
          appliesFrom: ExceptionScope.onward,
          status: ExceptionStatus.pending,
        ),
      ]);
      _snack('Request sent — waiting for Admin approval.');
    } catch (_) {
      _snack('Could not send your request. Check your connection.');
    }
  }

  /// An approved open-ended skip that nothing has ended yet, and that the
  /// customer hasn't already asked to end.
  bool _canStartAgain(
          DeliveryExceptionModel e, List<DeliveryExceptionModel> all) =>
      e.type == ExceptionType.skip &&
      e.appliesFrom == ExceptionScope.onward &&
      e.status == ExceptionStatus.approved &&
      !all.any((o) =>
          o.isResume &&
          o.status == ExceptionStatus.pending &&
          o.milkType == e.milkType &&
          o.slot == e.slot) &&
      !isReplacedBy(e, all, DateTime(9999));

  Future<void> _cancel(List<DeliveryExceptionModel> group) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this request?'),
        content:
            Text('${requestDates(group)}\n${describeRequest(group.first)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep it')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel request')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.firestoreService.cancelRequests(group);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Request cancelled.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Could not cancel it. Admin may have already answered it.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Change / skip delivery')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openForm,
        icon: const Icon(Icons.add),
        label: const Text('New request'),
      ),
      body: StreamBuilder<List<DeliveryExceptionModel>>(
        stream: _requests,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load your requests. Check your '
                  'connection and try again.',
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final requests = groupRequests(snapshot.data!)
            ..sort((a, b) => b.first.date.compareTo(a.first.date));
          if (requests.isEmpty) {
            return const EmptyState(
              icon: Icons.edit_calendar_outlined,
              message: 'No requests yet. Tap "New request" to skip milk or '
                  'change your quantity.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: requests.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final group = requests[i];
              final e = group.first;
              final color = _statusColor(context, e.status);
              final pending = e.status == ExceptionStatus.pending;
              final tile = ListTile(
                leading: CircleAvatar(
                  backgroundColor: color.withValues(alpha: 0.15),
                  child: Icon(
                    e.type == ExceptionType.skip
                        ? Icons.block
                        : Icons.local_drink_outlined,
                    color: color,
                  ),
                ),
                title: Text(requestDates(group)),
                subtitle: Text(
                  '${describeRequest(e)}\n${_statusLabel(e.status)}'
                  '${e.status == ExceptionStatus.rejected && e.note != null && e.note!.isNotEmpty ? ' — ${e.note}' : ''}',
                ),
                isThreeLine: true,
              );
              if (_canStartAgain(e, snapshot.data!)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    tile,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(72, 0, 12, 8),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          onPressed: () => _startAgain(e),
                          icon: const Icon(Icons.play_arrow, size: 18),
                          label: const Text('Start milk again'),
                        ),
                      ),
                    ),
                  ],
                );
              }
              if (!pending) return tile;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  tile,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(72, 0, 12, 8),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: () => _cancel(group),
                          icon: const Icon(Icons.close, size: 18),
                          label: const Text('Cancel request'),
                        ),
                        if (!e.isResume)
                          OutlinedButton.icon(
                            onPressed: () => _openForm(editing: group),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Edit'),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

enum _RequestKind { skip, changeQuantity }

/// How long a request lasts.
enum _Period {
  oneDay('One day'),
  range('Several days'),
  onward('Until I change it');

  const _Period(this.label);
  final String label;
}

class _RequestFormDialog extends StatefulWidget {
  const _RequestFormDialog(
      {required this.customerId,
      required this.milkTypes,
      required this.deliveries,
      this.initial});

  final String customerId;
  final List<MilkType> milkTypes;

  /// The customer's delivery entries: milk already marked today can't be
  /// changed any more.
  final List<DeliveryModel> deliveries;

  /// The unanswered request(s) being edited; null for a new request.
  final List<DeliveryExceptionModel>? initial;

  @override
  State<_RequestFormDialog> createState() => _RequestFormDialogState();
}

enum _SlotChoice {
  morning(DeliverySlot.morning),
  evening(DeliverySlot.evening),
  both(null);

  const _SlotChoice(this.slot);
  final DeliverySlot? slot;
}

class _RequestFormDialogState extends State<_RequestFormDialog> {
  static const List<double> _presets = [0.5, 1.0, 1.5, 2.0];
  static const double _custom = -1; // dropdown sentinel

  final _formKey = GlobalKey<FormState>();
  final _customController = TextEditingController();

  final DateTime _today = DateUtils.dateOnly(DateTime.now());
  late final DateTime _tomorrow =
      DateTime(_today.year, _today.month, _today.day + 1);

  _RequestKind _kind = _RequestKind.skip;
  _Period _period = _Period.oneDay;

  /// The day, or the first day of a longer request.
  DateTime? _date;

  /// Last day, for [_Period.range].
  DateTime? _toDate;

  /// The longest range one request can cover.
  static const int _maxDays = 31;

  /// Set once the customer tries to send, so errors don't show before that.
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial == null || initial.isEmpty) return;
    final first = initial.first;
    if (!first.date.isBefore(_today)) _date = first.date;
    if (initial.length > 1) {
      _period = _Period.range;
      if (_date != null) _toDate = initial.last.date;
    } else if (first.appliesFrom == ExceptionScope.onward) {
      _period = _Period.onward;
    }
    _milkType = first.milkType;
    _slotChoice = _SlotChoice.values.firstWhere((c) => c.slot == first.slot,
        orElse: () => _SlotChoice.both);
    if (first.type == ExceptionType.quantityChange) {
      _kind = _RequestKind.changeQuantity;
      final q = first.requestedQty ?? 1.0;
      if (_presets.contains(q)) {
        _quantityChoice = q;
      } else {
        _quantityChoice = _custom;
        _customController.text = '$q';
      }
    }
  }

  /// Null means all milk types (skip only). A quantity change needs one.
  MilkType? _milkType;

  /// Morning, evening or both slots. Both is stored as a null slot.
  _SlotChoice _slotChoice = _SlotChoice.both;
  double _quantityChoice = 1.0;

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  static int _daysBetween(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day)
          .difference(DateTime.utc(a.year, a.month, a.day))
          .inDays;

  void _setDate(DateTime date) => setState(() {
        _date = DateUtils.dateOnly(date);
        final to = _toDate;
        if (to != null &&
            (!to.isAfter(_date!) || _daysBetween(_date!, to) >= _maxDays)) {
          _toDate = null;
        }
      });

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? _tomorrow,
      firstDate: _today,
      lastDate: DateTime(_today.year + 1, _today.month, _today.day),
    );
    if (picked != null && mounted) _setDate(picked);
  }

  Future<void> _pickToDate() async {
    final from = _date;
    if (from == null) return;
    final next = DateTime(from.year, from.month, from.day + 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: _toDate ?? next,
      firstDate: next,
      lastDate: DateTime(from.year, from.month, from.day + _maxDays - 1),
      helpText: 'Last day',
    );
    if (picked != null && mounted) setState(() => _toDate = picked);
  }

  /// What still has to be fixed about the dates, or null.
  String? get _dateError {
    final date = _date;
    if (date == null) return 'Choose a day to continue.';
    if (_period == _Period.range && _toDate == null) {
      return 'Choose the last day.';
    }
    if (date != _today) return null;
    final marked = markedDeliveries(widget.deliveries,
        day: _today, milkType: _milkType, slot: _slotChoice.slot);
    if (marked.isEmpty) return null;
    final what = {
      for (final d in marked) '${d.timeSlot.label} ${_milkLabel(d.milkType)}'
    }.join(', ');
    final slot = _slotChoice.slot;
    final somePending = widget.deliveries.any((d) =>
        d.date == _today &&
        d.status == DeliveryStatus.pending &&
        (_milkType == null || d.milkType == _milkType) &&
        (slot == null || d.timeSlot == slot));
    return "Today's delivery is already done ($what). Start from tomorrow"
        '${somePending ? ', or choose only the milk that has not come yet' : ''}.';
  }

  void _submit() {
    setState(() => _tried = true);
    final valid = _formKey.currentState?.validate() ?? false;
    if (!valid || _dateError != null) return;

    final from = _date!;
    final change = _kind == _RequestKind.changeQuantity;
    final days =
        _period == _Period.range ? _daysBetween(from, _toDate!) + 1 : 1;
    // One record per day of a range, sent and answered together.
    Navigator.of(context).pop([
      for (var i = 0; i < days; i++)
        DeliveryExceptionModel(
          customerId: widget.customerId,
          date: DateTime(from.year, from.month, from.day + i),
          type: change ? ExceptionType.quantityChange : ExceptionType.skip,
          milkType: _milkType,
          slot: _slotChoice.slot,
          requestedQty: !change
              ? null
              : _quantityChoice == _custom
                  ? double.parse(_customController.text.trim())
                  : _quantityChoice,
          appliesFrom: _period == _Period.onward
              ? ExceptionScope.onward
              : ExceptionScope.single,
          status: ExceptionStatus.pending,
        ),
    ]);
  }

  /// One line saying what will happen, under the dates.
  String get _periodHint {
    final skip = _kind == _RequestKind.skip;
    return switch (_period) {
      _Period.oneDay =>
        skip ? 'No milk on this day only.' : 'New quantity on this day only.',
      _Period.range => _date == null || _toDate == null
          ? 'Up to $_maxDays days in a row.'
          : '${_daysBetween(_date!, _toDate!) + 1} days. After that, your '
              'usual delivery comes back by itself.',
      _Period.onward => skip
          ? 'No milk from this day until you ask to start again.'
          : 'From this day until you change it again.',
    };
  }

  List<Widget> _periodFields(ThemeData theme) {
    final other = _date != null && _date != _today && _date != _tomorrow;
    final error = _dateError;
    // The "already done" message shows at once; "choose a day" only after
    // trying to send.
    final showError = error != null &&
        (_tried ||
            (_date != null && !(_period == _Period.range && _toDate == null)));
    return [
      DropdownButtonFormField<_Period>(
        isExpanded: true,
        initialValue: _period,
        decoration: const InputDecoration(
          labelText: 'For how long',
          border: OutlineInputBorder(),
        ),
        items: [
          for (final p in _Period.values)
            DropdownMenuItem(value: p, child: Text(p.label)),
        ],
        onChanged: (p) => setState(() => _period = p ?? _period),
      ),
      const SizedBox(height: AppSpacing.md),
      Text(_period == _Period.oneDay ? 'Day' : 'First day',
          style: theme.textTheme.labelLarge),
      Wrap(
        spacing: AppSpacing.sm,
        children: [
          ChoiceChip(
            label: const Text('Today'),
            selected: _date == _today,
            onSelected: (_) => _setDate(_today),
          ),
          ChoiceChip(
            label: const Text('Tomorrow'),
            selected: _date == _tomorrow,
            onSelected: (_) => _setDate(_tomorrow),
          ),
          ChoiceChip(
            label: Text(other ? _dateFormat.format(_date!) : 'Other date…'),
            selected: other,
            onSelected: (_) => _pickDate(),
          ),
        ],
      ),
      if (_period == _Period.range) ...[
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: _date == null ? null : _pickToDate,
          icon: const Icon(Icons.date_range),
          label: Text(_toDate == null
              ? 'Pick the last day'
              : 'Until ${_dateFormat.format(_toDate!)}'),
        ),
      ],
      const SizedBox(height: AppSpacing.xs),
      Text(
        showError ? error : _periodHint,
        style: theme.textTheme.bodySmall
            ?.copyWith(color: showError ? theme.colorScheme.error : null),
      ),
      const SizedBox(height: AppSpacing.md),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'New request' : 'Edit request'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<_RequestKind>(
                segments: const [
                  ButtonSegment(
                      value: _RequestKind.skip,
                      label: Text('Skip'),
                      icon: Icon(Icons.block)),
                  ButtonSegment(
                      value: _RequestKind.changeQuantity,
                      label: Text('Change quantity'),
                      icon: Icon(Icons.local_drink_outlined)),
                ],
                selected: {_kind},
                onSelectionChanged: (s) => setState(() => _kind = s.first),
              ),
              const SizedBox(height: 16),
              ..._periodFields(Theme.of(context)),
              if (_kind == _RequestKind.changeQuantity ||
                  widget.milkTypes.length > 1) ...[
                DropdownButtonFormField<MilkType?>(
                  // Rebuilt when the kind changes: the "both" option is
                  // for a skip only.
                  key: ValueKey(_kind),
                  isExpanded: true,
                  initialValue: _milkType,
                  decoration: const InputDecoration(
                    labelText: 'Milk',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    if (_kind == _RequestKind.skip)
                      DropdownMenuItem<MilkType?>(
                          value: null,
                          child: Text(widget.milkTypes.length > 1
                              ? 'Both (${widget.milkTypes.map(_milkLabel).join(' and ')})'
                              : 'All milk')),
                    for (final t in widget.milkTypes)
                      DropdownMenuItem<MilkType?>(
                          value: t, child: Text(_milkLabel(t))),
                  ],
                  validator: (v) =>
                      (_kind == _RequestKind.changeQuantity && v == null)
                          ? 'Choose a milk type'
                          : null,
                  onChanged: (v) => setState(() => _milkType = v),
                ),
                const SizedBox(height: 16),
              ],
              SegmentedButton<_SlotChoice>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                      value: _SlotChoice.morning, label: Text('Morning')),
                  ButtonSegment(
                      value: _SlotChoice.evening, label: Text('Evening')),
                  ButtonSegment(value: _SlotChoice.both, label: Text('Both')),
                ],
                selected: {_slotChoice},
                onSelectionChanged: (c) =>
                    setState(() => _slotChoice = c.first),
              ),
              if (_kind == _RequestKind.changeQuantity) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<double>(
                  isExpanded: true,
                  initialValue: _quantityChoice,
                  decoration: const InputDecoration(
                    labelText: 'New quantity',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final q in _presets)
                      DropdownMenuItem(value: q, child: Text(_qtyLabel(q))),
                    const DropdownMenuItem(
                        value: _custom, child: Text('Custom…')),
                  ],
                  onChanged: (v) => setState(() => _quantityChoice = v ?? 1.0),
                ),
                if (_quantityChoice == _custom) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _customController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Custom quantity (litres)',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final q = double.tryParse(v?.trim() ?? '');
                      return (q == null || q <= 0)
                          ? 'Enter a quantity above 0'
                          : null;
                    },
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
            onPressed: _submit,
            child:
                Text(widget.initial == null ? 'Send request' : 'Save changes')),
      ],
    );
  }
}
