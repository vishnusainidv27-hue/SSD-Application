import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Central inbox of every customer's pending change/skip request
/// (Requirements §4.7). Approve or reject with an optional note; approving
/// takes effect immediately since the dashboard/history already read
/// exceptions live — there's no separate "apply to the delivery plan" step.
class ApprovalQueueScreen extends StatefulWidget {
  const ApprovalQueueScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
  });

  final AuthService authService;
  final FirestoreService firestoreService;

  @override
  State<ApprovalQueueScreen> createState() => _ApprovalQueueScreenState();
}

final DateFormat _dateFormat = DateFormat('EEE, dd-MMM-yyyy');

String _milkLabel(MilkType t) => t == MilkType.cow ? 'Cow' : 'Buffalo';
String _qtyLabel(double l) => l < 1 ? '${(l * 1000).round()} ml' : '$l L';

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

class _ApprovalQueueScreenState extends State<ApprovalQueueScreen> {
  late final Stream<List<DeliveryExceptionModel>> _pending =
      widget.firestoreService.watchPendingRequests();
  late final Stream<List<ShiftRequestModel>> _pendingShifts =
      widget.firestoreService.watchPendingShiftRequests();

  final Map<String, CustomerModel?> _customerCache = {};
  bool _busy = false;

  Future<CustomerModel?> _customerFor(String id) async {
    if (_customerCache.containsKey(id)) return _customerCache[id];
    final customer = await widget.firestoreService.getCustomer(id);
    _customerCache[id] = customer;
    return customer;
  }

  /// Answers one request, or every day of a multi-day skip at once.
  Future<void> _respond(
      List<DeliveryExceptionModel> group, bool approve) async {
    final request = group.first;
    String? note;
    if (!approve) {
      note = await showDialog<String>(
        context: context,
        builder: (_) => const _RejectNoteDialog(),
      );
      if (note == null) return; // cancelled
    }
    setState(() => _busy = true);
    try {
      await widget.firestoreService.respondToRequests(
        requests: group,
        approve: approve,
        adminUid: widget.authService.currentUserId ?? '',
        note: note,
      );
      if (approve) {
        // An approved skip or quantity change also updates any row already
        // made for that date. Best effort: the decision itself is saved.
        try {
          await DeliveryPlanningService(
            firestoreService: widget.firestoreService,
            pricingService: PricingService(),
          ).refreshCustomer(request.customerId);
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content:
                Text(approve ? 'Request approved.' : 'Request rejected.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not save your decision. Please try again.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Approve: the customer's shift changes and their milk lines move into it
  /// ([FirestoreService.respondToShiftRequest]), then today's and later
  /// planned deliveries follow. Reject: nothing on the customer changes.
  Future<void> _respondShift(ShiftRequestModel request, bool approve) async {
    String? note;
    if (!approve) {
      note = await showDialog<String>(
        context: context,
        builder: (_) => const _RejectNoteDialog(),
      );
      if (note == null) return; // cancelled
    }
    setState(() => _busy = true);
    try {
      await widget.firestoreService.respondToShiftRequest(
        request: request,
        approve: approve,
        adminUid: widget.authService.currentUserId ?? '',
        note: note,
      );
      _customerCache.remove(request.customerId);
      if (approve) {
        try {
          await DeliveryPlanningService(
            firestoreService: widget.firestoreService,
            pricingService: PricingService(),
          ).refreshCustomer(request.customerId);
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(approve
                ? 'Shift changed to ${request.toShift.label}.'
                : 'Shift request rejected.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not save your decision. Please try again.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _decisionButtons(VoidCallback onReject, VoidCallback onApprove) => Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : onReject,
              child: const Text('Reject'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : onApprove,
              child: const Text('Approve'),
            ),
          ),
        ],
      );

  Widget _shiftCard(ShiftRequestModel request) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FutureBuilder<CustomerModel?>(
              future: _customerFor(request.customerId),
              builder: (context, custSnap) => Text(
                custSnap.data?.name ?? 'Loading…',
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.swap_horiz, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Shift change: ${request.fromShift.label} → '
                    '${request.toShift.label}',
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            if (request.createdAt != null) ...[
              const SizedBox(height: 4),
              Text('Asked on ${_dateFormat.format(request.createdAt!)}',
                  style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 4),
            Text(
              'Approving moves all their milk to the '
              '${request.toShift.label} shift from today.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _decisionButtons(() => _respondShift(request, false),
                () => _respondShift(request, true)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Approval queue')),
      body: StreamBuilder<List<ShiftRequestModel>>(
        stream: _pendingShifts,
        builder: (context, shiftSnap) =>
            StreamBuilder<List<DeliveryExceptionModel>>(
          stream: _pending,
          builder: (context, snapshot) {
            if (snapshot.hasError || shiftSnap.hasError) {
              return const EmptyState(
                icon: Icons.error_outline,
                message: 'Could not load requests. Check your connection.',
              );
            }
            if (!snapshot.hasData || !shiftSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final shiftRequests = shiftSnap.data!;
            final requests = groupRequests(snapshot.data!);
            if (requests.isEmpty && shiftRequests.isEmpty) {
              return const EmptyState(
                  icon: Icons.check_circle_outline,
                  message: 'No pending requests.');
            }
            return ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: shiftRequests.length + requests.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                if (index < shiftRequests.length) {
                  return _shiftCard(shiftRequests[index]);
                }
                final group = requests[index - shiftRequests.length];
                final request = group.first;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FutureBuilder<CustomerModel?>(
                          future: _customerFor(request.customerId),
                          builder: (context, custSnap) => Text(
                            custSnap.data?.name ?? 'Loading…',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(group.length == 1
                            ? _dateFormat.format(request.date)
                            : '${DateFormat('EEE dd-MMM').format(request.date)} to '
                                '${_dateFormat.format(group.last.date)} '
                                '(${group.length} days)'),
                        const SizedBox(height: 4),
                        Text(_describe(request)),
                        const SizedBox(height: 12),
                        _decisionButtons(() => _respond(group, false),
                            () => _respond(group, true)),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _RejectNoteDialog extends StatefulWidget {
  const _RejectNoteDialog();

  @override
  State<_RejectNoteDialog> createState() => _RejectNoteDialogState();
}

class _RejectNoteDialogState extends State<_RejectNoteDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reject request'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Note for the customer (optional)',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Reject'),
        ),
      ],
    );
  }
}
