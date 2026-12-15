import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Customer's "Skip a day" / "Change quantity" request flow, plus the status
/// and history of everything they've asked for so far (Requirements §5.5).
/// A request always needs Admin's approval before it takes effect — the old
/// plan stays in force until then (see [plannedDeliveriesForDate]).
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

String _describe(DeliveryExceptionModel e) {
  final scope =
      e.appliesFrom == ExceptionScope.onward ? ' (from this date onward)' : '';
  final slot = e.slot == null ? 'both slots' : e.slot!.label;
  if (e.type == ExceptionType.skip) {
    final milk = e.milkType == null ? 'all milk' : _milkLabel(e.milkType!);
    return 'Skip $milk · $slot';
  }
  return '${_milkLabel(e.milkType!)} · $slot: ${_qtyLabel(e.requestedQty ?? 0)}$scope';
}

/// "Tue, 16-Dec-2026" for one day, "16-Dec to 18-Dec-2026 (3 days)" for a
/// multi-day skip.
String _dateRange(List<DeliveryExceptionModel> group) {
  if (group.length == 1) return _dateFormat.format(group.single.date);
  return '${DateFormat('EEE dd-MMM').format(group.first.date)} to '
      '${_dateFormat.format(group.last.date)} (${group.length} days)';
}

class _RequestsScreenState extends State<RequestsScreen> {
  late final Stream<List<DeliveryExceptionModel>> _requests =
      widget.firestoreService.watchExceptions(widget.customerId);

  /// New request, or (with [editing]) change a request Admin hasn't
  /// answered yet: the old one is withdrawn and the edited one sent.
  Future<void> _openForm({List<DeliveryExceptionModel>? editing}) async {
    final subs =
        await widget.firestoreService.getSubscriptions(widget.customerId);
    if (!mounted) return;
    if (subs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No milk subscription on file — contact Admin.')));
      return;
    }
    final requests = await showDialog<List<DeliveryExceptionModel>>(
      context: context,
      builder: (_) => _RequestFormDialog(
        customerId: widget.customerId,
        milkTypes: {for (final s in subs) s.milkType}.toList(),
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

  Future<void> _cancel(List<DeliveryExceptionModel> group) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this request?'),
        content: Text('${_dateRange(group)}\n${_describe(group.first)}'),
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
              message: 'No requests yet. Tap "New request" to skip a day or '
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
                title: Text(_dateRange(group)),
                subtitle: Text(
                  '${_describe(e)}\n${_statusLabel(e.status)}'
                  '${e.status == ExceptionStatus.rejected && e.note != null && e.note!.isNotEmpty ? ' — ${e.note}' : ''}',
                ),
                isThreeLine: true,
              );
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

class _RequestFormDialog extends StatefulWidget {
  const _RequestFormDialog(
      {required this.customerId, required this.milkTypes, this.initial});

  final String customerId;
  final List<MilkType> milkTypes;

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

  DateTime? _date;

  /// Last day of a multi-day skip; null = just [_date].
  DateTime? _toDate;
  _RequestKind _kind = _RequestKind.skip;

  /// The longest skip one request can cover.
  static const int _maxSkipDays = 31;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial == null || initial.isEmpty) return;
    final first = initial.first;
    _date = first.date;
    if (initial.length > 1) _toDate = initial.last.date;
    _milkType = first.milkType;
    _slotChoice = _SlotChoice.values.firstWhere((c) => c.slot == first.slot,
        orElse: () => _SlotChoice.both);
    if (first.type == ExceptionType.quantityChange) {
      _kind = _RequestKind.changeQuantity;
      _milkType = first.milkType;
      _slotChoice = _SlotChoice.values.firstWhere((c) => c.slot == first.slot,
          orElse: () => _SlotChoice.both);
      _scope = first.appliesFrom;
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
  ExceptionScope _scope = ExceptionScope.single;
  double _quantityChoice = 1.0;

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final tomorrow =
        DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? tomorrow,
      firstDate: tomorrow,
      lastDate: tomorrow.add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() {
        _date = picked;
        if (_toDate != null &&
            (!_toDate!.isAfter(picked) ||
                _toDate!.difference(picked).inDays >= _maxSkipDays)) {
          _toDate = null;
        }
      });
    }
  }

  Future<void> _pickToDate() async {
    final from = _date;
    if (from == null) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: _toDate ?? from.add(const Duration(days: 1)),
      firstDate: from,
      lastDate: from.add(const Duration(days: _maxSkipDays - 1)),
      helpText: 'Skip until (last day)',
    );
    if (picked != null) {
      setState(() => _toDate = picked.isAfter(from) ? picked : null);
    }
  }

  void _submit() {
    if (_date == null) {
      setState(() {}); // trigger the "pick a date" validator text below
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_kind == _RequestKind.changeQuantity && _milkType == null) {
      setState(() {}); // shows the "choose a milk type" validator
      return;
    }
    final slot = _slotChoice.slot;
    if (_kind == _RequestKind.skip) {
      // One request per day, for the milk and slot chosen (null = all).
      final from = DateUtils.dateOnly(_date!);
      final days = _toDate == null
          ? 1
          : DateUtils.dateOnly(_toDate!).difference(from).inDays + 1;
      Navigator.of(context).pop([
        for (var i = 0; i < days; i++)
          DeliveryExceptionModel(
            customerId: widget.customerId,
            date: DateTime(from.year, from.month, from.day + i),
            type: ExceptionType.skip,
            milkType: _milkType,
            slot: slot,
            status: ExceptionStatus.pending,
          ),
      ]);
      return;
    }
    final request = DeliveryExceptionModel(
      customerId: widget.customerId,
      date: _date!,
      type: ExceptionType.quantityChange,
      milkType: _milkType,
      slot: slot,
      requestedQty: _quantityChoice == _custom
          ? double.parse(_customController.text.trim())
          : _quantityChoice,
      appliesFrom: _scope,
      status: ExceptionStatus.pending,
    );
    Navigator.of(context).pop([request]);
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
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event),
                label: Text(_date == null
                    ? (_kind == _RequestKind.skip
                        ? 'Skip from (first day)'
                        : 'Pick an upcoming date')
                    : _dateFormat.format(_date!)),
              ),
              if (_kind == _RequestKind.skip && _date != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _pickToDate,
                  icon: const Icon(Icons.date_range),
                  label: Text(_toDate == null
                      ? 'Skip more days? Pick the last day'
                      : 'Until ${_dateFormat.format(_toDate!)}'),
                ),
                const SizedBox(height: 4),
                Text(
                  _toDate == null
                      ? 'Skips this one day.'
                      : 'Skips ${_toDate!.difference(_date!).inDays + 1} days '
                          'in a row.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_toDate != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() => _toDate = null),
                      child: const Text('Just one day'),
                    ),
                  ),
              ],
              if (_date == null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Choose a date to continue.',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontSize: 12)),
                ),
              const SizedBox(height: 16),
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
              if (_kind == _RequestKind.changeQuantity ||
                  widget.milkTypes.length > 1) ...[
                DropdownButtonFormField<MilkType?>(
                  // Rebuilt when the kind changes: the "both" option is
                  // for a skip only.
                  key: ValueKey(_kind),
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
                segments: const [
                  ButtonSegment(
                      value: _SlotChoice.morning,
                      label: Text('Morning'),
                      icon: Icon(Icons.wb_sunny_outlined)),
                  ButtonSegment(
                      value: _SlotChoice.evening,
                      label: Text('Evening'),
                      icon: Icon(Icons.nights_stay_outlined)),
                  ButtonSegment(value: _SlotChoice.both, label: Text('Both')),
                ],
                selected: {_slotChoice},
                onSelectionChanged: (c) =>
                    setState(() => _slotChoice = c.first),
              ),
              if (_kind == _RequestKind.changeQuantity) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<double>(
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
                const SizedBox(height: 16),
                Text('Apply this change:',
                    style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 8),
                SegmentedButton<ExceptionScope>(
                  segments: const [
                    ButtonSegment(
                        value: ExceptionScope.single,
                        label: Text('This date only')),
                    ButtonSegment(
                        value: ExceptionScope.onward,
                        label: Text('From this date onward')),
                  ],
                  selected: {_scope},
                  onSelectionChanged: (s) => setState(() => _scope = s.first),
                ),
                if (_scope == ExceptionScope.onward)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Applies from this date until you change it again.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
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
