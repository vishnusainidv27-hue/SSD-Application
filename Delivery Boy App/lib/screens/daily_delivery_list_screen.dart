import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ssd_ads/ssd_ads.dart';
import 'package:ssd_shared/ssd_shared.dart';
import 'package:url_launcher/url_launcher.dart';

import '../utils/delivery_list_entry.dart';
import 'bottle_packing_screen.dart';
import 'delivered_quantity_dialog.dart';
import 'delivery_summary_screen.dart';
import 'not_delivered_dialog.dart';

/// Today's assigned deliveries, grouped by Society → Block (Requirements
/// §6.2). One tap marks an entry Delivered; Not Delivered requires a reason.
///
/// The day's rows are built by this app itself
/// ([DeliveryPlanningService.generateTodayForDeliveryBoy]) when it opens, when
/// it comes back to the front, and at 12 AM, so the list is there for the new
/// day without anyone opening the Admin app. Rows and customers are live
/// listeners, so a skip, a quantity change or a new customer shows at once.
/// A skipped or not-delivered row stays on the list with a highlighted note
/// and no buttons, so it's clear no milk goes there today.
/// Marks sync to Admin's tracking dashboard immediately (both read the same
/// live `deliveries` collection) and, per Requirements §6.5, queue locally
/// and sync automatically if there's no signal (Firestore's built-in offline
/// persistence, enabled in main.dart).
class DailyDeliveryListScreen extends StatefulWidget {
  const DailyDeliveryListScreen({
    super.key,
    required this.deliveryBoyId,
    required this.firestoreService,
    required this.onSignOut,
    this.planningService,
  });

  final String deliveryBoyId;
  final FirestoreService firestoreService;
  final VoidCallback onSignOut;

  /// Defaults to one built from [firestoreService].
  final DeliveryPlanningService? planningService;

  @override
  State<DailyDeliveryListScreen> createState() =>
      _DailyDeliveryListScreenState();
}

/// What the delivery boy can change a marked delivery to.
enum _Mark { delivered, differentQuantity, notDelivered, undo }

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

class _ProgressHeader extends StatelessWidget {
  const _ProgressHeader(
      {required this.completed, required this.total, required this.skipped});

  final int completed;
  final int total;
  final int skipped;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = total == 0 ? 0.0 : completed / total;
    return Card(
      margin: EdgeInsets.zero,
      color: AppTheme.brandNavy,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 4,
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                    valueColor:
                        const AlwaysStoppedAnimation(AppTheme.brandGold),
                  ),
                  Icon(Icons.local_shipping_outlined,
                      color: Colors.white.withValues(alpha: 0.9), size: 20),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$completed of $total delivered',
                    style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    skipped == 0
                        ? "Today's route"
                        : "Today's route · $skipped skipped, no milk",
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: Colors.white.withValues(alpha: 0.8)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyDeliveryListScreenState extends State<DailyDeliveryListScreen>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  String _query = '';
  DeliverySlot? _slot;
  bool _busyId(String id) => _busy.contains(id);
  final Set<String> _busy = {};

  /// The day on screen. Moves to the new day at 12 AM (timer) or when the app
  /// comes back to the front on a later day.
  DateTime _day = PriceModel.dateOnly(DateTime.now());
  late Stream<List<DeliveryModel>> _deliveries = _watchDay();
  late final Stream<List<CustomerModel>> _customers = widget.firestoreService
      .watchCustomersForDeliveryBoy(widget.deliveryBoyId);
  Timer? _midnight;
  DateTime? _lastBuilt;

  late final DeliveryPlanningService _planning = widget.planningService ??
      DeliveryPlanningService(
          firestoreService: widget.firestoreService,
          pricingService: PricingService());

  Stream<List<DeliveryModel>> _watchDay() => widget.firestoreService
      .watchDeliveriesForDate(widget.deliveryBoyId, _day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnight();
    _buildDay();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkDay();
  }

  /// Fires a few seconds after the next 12 AM.
  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1, 0, 0, 5);
    _midnight = Timer(next.difference(now), () {
      _checkDay();
      _scheduleMidnight();
    });
  }

  /// Switches to the new day if the date changed, and rebuilds the day's rows
  /// when it changed or the last build is over 15 minutes old.
  void _checkDay() {
    final today = PriceModel.dateOnly(DateTime.now());
    if (today != _day) {
      setState(() {
        _day = today;
        _deliveries = _watchDay();
      });
      _scheduleMidnight();
      _buildDay();
    } else if (_lastBuilt == null ||
        DateTime.now().difference(_lastBuilt!) > const Duration(minutes: 15)) {
      _buildDay();
    }
  }

  /// Creates today's missing rows. Rows that exist are never changed, so
  /// running it again is safe. A failure (e.g. no signal) is retried on the
  /// next resume; the rows Admin's app made still show meanwhile.
  Future<void> _buildDay() async {
    _lastBuilt = DateTime.now();
    try {
      await _planning.generateTodayForDeliveryBoy(widget.deliveryBoyId,
          today: _day);
    } catch (e) {
      _lastBuilt = null;
      debugPrint('Could not build today\'s list: $e');
    }
  }

  static List<DeliveryListEntry> _join(
      List<DeliveryModel> deliveries, List<CustomerModel> customers) {
    final byId = {for (final c in customers) c.id: c};
    return [
      for (final d in deliveries)
        if (byId[d.customerId] != null)
          DeliveryListEntry(delivery: d, customer: byId[d.customerId]!),
    ];
  }

  Future<void> _navigate(CustomerModel customer) async {
    if (!customer.hasLocation) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No map location saved for this customer.')));
      return;
    }
    final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query='
        '${customer.latitude},${customer.longitude}');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not open Maps.')));
    }
  }

  /// Opens the phone's dialer with the customer's number filled in (the
  /// delivery boy taps call there, so no call permission is needed). With an
  /// alternate number too, asks which one.
  Future<void> _call(CustomerModel customer) async {
    final numbers = [
      for (final n in [customer.mobile, customer.alternateMobile])
        if (n.trim().isNotEmpty) n.trim(),
    ];
    if (numbers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No phone number saved for this customer.')));
      return;
    }
    final number = numbers.length == 1
        ? numbers.single
        : await showModalBottomSheet<String>(
            context: context,
            builder: (context) => SafeArea(
              // Scrolls, so it fits in landscape too.
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    title: Text('Call ${customer.name}',
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  for (final (i, n) in numbers.indexed)
                    ListTile(
                      leading: const Icon(Icons.call_outlined),
                      title: Text(n),
                      subtitle: Text(i == 0 ? 'Mobile' : 'Alternate number'),
                      onTap: () => Navigator.of(context).pop(n),
                    ),
                ],
              ),
            ),
          );
    if (number == null || !mounted) return;
    if (!await launchUrl(Uri(scheme: 'tel', path: number))) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the phone dialer.')));
    }
  }

  /// Saves [status] on [e]'s row: delivered / not delivered (a mark), or
  /// pending (undo a mistaken mark). [givenLitres] is what the customer took
  /// when it isn't the planned quantity.
  Future<void> _setStatus(DeliveryListEntry e, DeliveryStatus status,
      {String? remark, double? givenLitres}) async {
    setState(() => _busy.add(e.delivery.id));
    try {
      if (status == DeliveryStatus.pending) {
        await widget.firestoreService.unmarkDelivery(e.delivery);
      } else {
        // Never record a delivery of 0 L (it would be billed as ₹0): use the
        // customer's planned quantity, or send the delivery boy to Admin.
        final litres = await _planning.quantityToRestore(e.delivery);
        if (litres <= 0 &&
            givenLitres == null &&
            status == DeliveryStatus.delivered) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('This delivery has no quantity. Ask Admin to '
                    'set it first.')));
          }
          return;
        }
        await widget.firestoreService.markDelivery(
            e.delivery.withQuantity(litres).markedByDeliveryBoy(
                  status,
                  deliveryBoyId: widget.deliveryBoyId,
                  givenLitres: givenLitres,
                  remark: remark,
                ));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not save. Try again.')));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(e.delivery.id));
    }
  }

  Future<void> _markDelivered(DeliveryListEntry e) =>
      _setStatus(e, DeliveryStatus.delivered);

  /// The customer took more or less than planned at the door: asks how much,
  /// for today only, and marks it delivered with that quantity.
  Future<void> _markDifferentQuantity(DeliveryListEntry e) async {
    final litres = await showDialog<double>(
      context: context,
      builder: (_) => DeliveredQuantityDialog(
        customerName: e.customer.name,
        milkLabel: _milkLabel(e.delivery.milkType),
        plannedLitres: e.delivery.originalLitres,
      ),
    );
    if (litres == null || !mounted) return; // cancelled
    await _setStatus(e, DeliveryStatus.delivered, givenLitres: litres);
  }

  Future<void> _markNotDelivered(DeliveryListEntry e) async {
    final remark = await showDialog<String>(
      context: context,
      builder: (_) => const NotDeliveredDialog(),
    );
    if (remark == null || !mounted) return; // cancelled
    await _setStatus(e, DeliveryStatus.notDelivered, remark: remark);
  }

  /// Fixes a mistaken mark: switch to the other status, or back to "not
  /// marked yet" so the Delivered / Not delivered buttons show again.
  Future<void> _changeStatus(DeliveryListEntry e) async {
    final current = e.delivery.status;
    final choice = await showModalBottomSheet<_Mark>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text('Change status · ${e.customer.name}',
                  style: Theme.of(ctx).textTheme.titleMedium),
              subtitle: Text('Now: ${_statusLabel(current)}'),
            ),
            if (current != DeliveryStatus.delivered)
              ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: const Text('Delivered'),
                onTap: () => Navigator.pop(ctx, _Mark.delivered),
              ),
            ListTile(
              leading: const Icon(Icons.local_drink_outlined),
              title: const Text('Delivered, different quantity'),
              subtitle: const Text('The customer took more or less today'),
              onTap: () => Navigator.pop(ctx, _Mark.differentQuantity),
            ),
            if (current != DeliveryStatus.notDelivered)
              ListTile(
                leading: const Icon(Icons.block_outlined),
                title: const Text('Not delivered'),
                subtitle: const Text('You will be asked for the reason'),
                onTap: () => Navigator.pop(ctx, _Mark.notDelivered),
              ),
            ListTile(
              leading: const Icon(Icons.undo),
              title: const Text('Undo: not marked yet'),
              subtitle: const Text(
                  'Shows the Delivered / Not delivered buttons again'),
              onTap: () => Navigator.pop(ctx, _Mark.undo),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case _Mark.delivered:
        await _markDelivered(e);
      case _Mark.differentQuantity:
        await _markDifferentQuantity(e);
      case _Mark.notDelivered:
        await _markNotDelivered(e);
      case _Mark.undo:
        await _setStatus(e, DeliveryStatus.pending);
    }
  }

  Widget _changeButton(DeliveryListEntry e, bool busy) => Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: busy ? null : () => _changeStatus(e),
          icon: busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.edit_outlined, size: 18),
          label: const Text('Change'),
        ),
      );

  Widget _tile(DeliveryListEntry e) {
    final theme = Theme.of(context);
    final c = e.customer;
    final color = _statusColor(context, e.delivery.status);
    final skipped = e.delivery.status == DeliveryStatus.skipped;
    final busy = _busyId(e.delivery.id);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      // Solid (not see-through) light gold, so the card's shadow doesn't
      // show through and turn it grey.
      color: skipped
          ? Color.alphaBlend(AppTheme.brandGold.withValues(alpha: 0.12),
              theme.cardTheme.color ?? theme.colorScheme.surface)
          : null,
      shape: skipped
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppTheme.brandGold, width: 1.5))
          : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name, style: theme.textTheme.titleMedium),
                      Text(
                        'Flat ${c.flatNumber}, Floor ${c.floor}'
                        '${c.landmark.isEmpty ? '' : ' · ${c.landmark}'}',
                        style: theme.textTheme.bodySmall,
                      ),
                      Text.rich(TextSpan(children: [
                        TextSpan(
                          text:
                              '${_milkLabel(e.delivery.milkType)} · ${e.delivery.timeSlot.label} · '
                              '${skipped ? 'no milk' : '${e.delivery.quantityLitres} L'}',
                        ),
                        // Bucket customer: the whole quantity goes in one
                        // bucket of that size, not in bottles.
                        if (!skipped && c.packing == PackingType.bucket)
                          const TextSpan(
                            text: ' · in 1 bucket',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                      ])),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Call customer',
                  icon: const Icon(Icons.call_outlined),
                  onPressed: () => _call(c),
                ),
                IconButton(
                  tooltip: 'Navigate',
                  icon: const Icon(Icons.directions_outlined),
                  onPressed: () => _navigate(c),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (skipped)
              const _Note(
                color: AppTheme.brandGold,
                icon: Icons.event_busy_outlined,
                title: 'No milk today. Do not deliver.',
                detail: 'This delivery is skipped for today.',
              )
            else if (e.delivery.status == DeliveryStatus.notDelivered) ...[
              _Note(
                color: theme.colorScheme.error,
                icon: Icons.block_outlined,
                title: 'Not delivered today',
                detail: e.delivery.remark,
              ),
              _changeButton(e, busy),
            ] else if (e.delivery.status == DeliveryStatus.delivered) ...[
              if (e.delivery.plannedLitres != null)
                Text(e.delivery.remark ?? '',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
              Row(
                children: [
                  Chip(
                    avatar: Icon(Icons.check_circle, size: 18, color: color),
                    label: Text(_statusLabel(e.delivery.status)),
                    backgroundColor: color.withValues(alpha: 0.15),
                  ),
                  const Spacer(),
                  _changeButton(e, busy),
                ],
              ),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy ? null : () => _markNotDelivered(e),
                      child: const Text('Not delivered'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: busy ? null : () => _markDelivered(e),
                      child: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Delivered'),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: busy ? null : () => _markDifferentQuantity(e),
                  icon: const Icon(Icons.local_drink_outlined, size: 18),
                  label: const Text('Delivered, different quantity'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The menu drawer: today's list (this screen), summary, bottle packing,
  /// log out.
  Widget _menu(BuildContext context) {
    void open(Widget screen) {
      Navigator.of(context).pop(); // close the drawer
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));
    }

    final theme = Theme.of(context);
    return Drawer(
      child: SafeArea(
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child:
                  Text('SSD Farm Delivery', style: theme.textTheme.titleLarge),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.local_shipping_outlined),
              title: const Text('Today\'s deliveries'),
              selected: true,
              onTap: () => Navigator.of(context).pop(),
            ),
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('Bottle packing'),
              subtitle: const Text('Milk and bottles for the day'),
              onTap: () => open(BottlePackingScreen(
                deliveryBoyId: widget.deliveryBoyId,
                firestoreService: widget.firestoreService,
              )),
            ),
            ListTile(
              leading: const Icon(Icons.summarize_outlined),
              title: const Text('Summary'),
              onTap: () => open(DeliverySummaryScreen(
                deliveryBoyId: widget.deliveryBoyId,
                firestoreService: widget.firestoreService,
              )),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Log out'),
              onTap: () {
                Navigator.of(context).pop();
                widget.onSignOut();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Today\'s deliveries'),
        actions: [
          NotificationCentre(
              userId: widget.deliveryBoyId,
              firestoreService: widget.firestoreService),
          const AdPrivacyOptionsButton(),
        ],
      ),
      drawer: _menu(context),
      body: StreamBuilder<List<CustomerModel>>(
        stream: _customers,
        builder: (context, customerSnap) {
          return StreamBuilder<List<DeliveryModel>>(
            stream: _deliveries,
            builder: (context, snapshot) {
              if (snapshot.hasError || customerSnap.hasError) {
                return const EmptyState(
                  icon: Icons.error_outline,
                  message: 'Could not load your list. Check your connection.',
                );
              }
              if (!snapshot.hasData || !customerSnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final all = _join(snapshot.data!, customerSnap.data!);
              final shown =
                  filterDeliveryEntries(all, query: _query, slot: _slot);
              final grouped = groupBySocietyAndBlock(shown);

              final completed = all
                  .where((e) => e.delivery.status == DeliveryStatus.delivered)
                  .length;
              final skippedCount = all
                  .where((e) => e.delivery.status == DeliveryStatus.skipped)
                  .length;
              final actionableTotal = all.length - skippedCount;

              // One scrolling list, header and filters included, so the cards
              // still get the screen in landscape or with large text (pinned,
              // the header left almost no room for the list).
              return ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                        AppSpacing.md, AppSpacing.md, AppSpacing.sm),
                    child: _ProgressHeader(
                        completed: completed,
                        total: actionableTotal,
                        skipped: skippedCount),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                    child: TextField(
                      controller: _searchController,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: const InputDecoration(
                        hintText: 'Search society or customer name',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                    child: Row(children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _slot == null,
                        onSelected: (_) => setState(() => _slot = null),
                      ),
                      for (final s in DeliverySlot.values) ...[
                        const SizedBox(width: AppSpacing.sm),
                        ChoiceChip(
                          label: Text(s.label),
                          selected: _slot == s,
                          onSelected: (_) => setState(() => _slot = s),
                        ),
                      ],
                    ]),
                  ),
                  if (all.isEmpty)
                    const EmptyState(
                      icon: Icons.local_shipping_outlined,
                      message: 'No deliveries assigned for today. Ask Admin '
                          'to check your assigned customers.',
                    )
                  else if (shown.isEmpty)
                    const EmptyState(
                        icon: Icons.search_off, message: 'No matches.')
                  else ...[
                    for (final society in grouped.keys) ...[
                      SectionHeader(society,
                          icon: Icons.apartment_outlined,
                          topGap: society == grouped.keys.first),
                      for (final block in grouped[society]!.keys) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                          child: Text('Block $block',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(color: AppTheme.brandGold)),
                        ),
                        for (final e in grouped[society]![block]!) _tile(e),
                      ],
                    ],
                    const SizedBox(height: 12),
                  ],
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// A highlighted note on a delivery card instead of the mark buttons: a
/// skipped day (no milk today) or a row already marked not delivered.
class _Note extends StatelessWidget {
  const _Note({
    required this.color,
    required this.icon,
    required this.title,
    this.detail,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                if (detail != null && detail!.isNotEmpty)
                  Text(detail!, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
