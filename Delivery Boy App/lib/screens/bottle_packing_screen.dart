import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// The day's packing sheet: litres per milk, and how many 1 L / 0.5 L / 6 L
/// bottles to fill, from the final delivery list (Requirements §6.6).
/// Tomorrow by default, since packing is done the night before. Skipped
/// deliveries are not counted; Admin's changes and approved requests are.
class BottlePackingScreen extends StatefulWidget {
  const BottlePackingScreen({
    super.key,
    required this.deliveryBoyId,
    required this.firestoreService,
  });

  final String deliveryBoyId;
  final FirestoreService firestoreService;

  @override
  State<BottlePackingScreen> createState() => _BottlePackingScreenState();
}

enum _Day { today, tomorrow }

/// Packing is done per delivery slot, never both together.
enum _Slot {
  morning(DeliverySlot.morning, 'Morning'),
  evening(DeliverySlot.evening, 'Evening');

  const _Slot(this.slot, this.label);
  final DeliverySlot slot;
  final String label;
}

class _Data {
  _Data(this.rows, this.customers);
  final List<DeliveryModel> rows;
  final Map<String, CustomerModel> customers;
}

class _BottlePackingScreenState extends State<BottlePackingScreen> {
  _Day _day = _Day.tomorrow;
  _Slot _slot = _Slot.morning;
  _Data? _data;
  Object? _error;
  bool _loading = true;

  /// Bumped on every load, so a slow older load can never overwrite a newer
  /// one (for example tapping Today and then Tomorrow quickly).
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  DateTime get _date {
    final today = DateUtils.dateOnly(DateTime.now());
    return _day == _Day.today ? today : today.add(const Duration(days: 1));
  }

  Future<_Data> _load() async {
    final planning = DeliveryPlanningService(
      firestoreService: widget.firestoreService,
      pricingService: PricingService(),
    );
    final rows =
        await planning.finalDayForDeliveryBoy(widget.deliveryBoyId, day: _date);
    final customers = await widget.firestoreService
        .getCustomersForDeliveryBoy(widget.deliveryBoyId);
    return _Data(rows, {for (final c in customers) c.id: c});
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _load();
      if (!mounted || generation != _generation) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  BottlePacking _packing(_Data data) => BottlePacking.from([
        for (final d in data.rows)
          if (d.status != DeliveryStatus.skipped &&
              d.originalLitres > 0 &&
              d.timeSlot == _slot.slot)
            PackingLine(
              customerName: data.customers[d.customerId]?.name ?? 'Customer',
              bucket:
                  data.customers[d.customerId]?.packing == PackingType.bucket,
              milkType: d.milkType,
              // What was packed, even if less was given at the door.
              litres: d.originalLitres,
            ),
      ]);

  String get _heading {
    final day = _day == _Day.today ? 'today' : 'tomorrow';
    return 'Total for $day ${_slot.label.toLowerCase()}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bottle packing'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      body: Builder(
        builder: (context) {
          final header = <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
              child: SegmentedButton<_Day>(
                segments: const [
                  ButtonSegment(value: _Day.today, label: Text('Today')),
                  ButtonSegment(value: _Day.tomorrow, label: Text('Tomorrow')),
                ],
                selected: {_day},
                onSelectionChanged: (s) {
                  _day = s.first;
                  _reload();
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Text(DateFormat('EEEE, dd-MMM-yyyy').format(_date),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          ];
          if (_error != null) {
            return ListView(children: [
              ...header,
              const EmptyState(
                icon: Icons.error_outline,
                message: 'Could not load the list. Check your connection.',
              ),
            ]);
          }
          if (_loading || _data == null) {
            return ListView(children: [
              ...header,
              const Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            ]);
          }
          final data = _data!;
          final packing = _packing(data);
          return ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            children: [
              ...header,
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
                child: SegmentedButton<_Slot>(
                  segments: [
                    for (final s in _Slot.values)
                      ButtonSegment(
                        value: s,
                        label: Text(s.label),
                        icon: Icon(s == _Slot.morning
                            ? Icons.wb_sunny_outlined
                            : Icons.nights_stay_outlined),
                      ),
                  ],
                  selected: {_slot},
                  onSelectionChanged: (v) => setState(() => _slot = v.first),
                ),
              ),
              if (packing.isEmpty)
                const EmptyState(
                  icon: Icons.inventory_2_outlined,
                  message: 'No milk to pack for this slot.',
                )
              else
                _Sheet(packing: packing, heading: _heading),
            ],
          );
        },
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.packing, required this.heading});

  final BottlePacking packing;
  final String heading;

  static const _l = BottlePacking.litresText;
  static const _milk = BottlePacking.milkName;
  static const _code = BottlePacking.code;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(
        ClipboardData(text: packing.toText(heading: heading)));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Copied. Paste it in WhatsApp or anywhere.')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final milks = [
      for (final t in MilkType.values)
        if (packing.byMilk[t]!.bottles > 0) t,
    ];
    final packedMilks = [
      for (final t in MilkType.values)
        if (packing.byMilk[t]!.bottles > 0 ||
            packing.byMilk[t]!.bucketCount > 0)
          t,
    ];
    Widget row(String label, String value, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: bold
                        ? const TextStyle(fontWeight: FontWeight.w700)
                        : null),
              ),
              Text(value,
                  style: TextStyle(
                      fontWeight: bold ? FontWeight.w700 : FontWeight.w600)),
            ],
          ),
        );
    Widget card(List<Widget> children) => Card(
          margin: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: SectionHeader(heading, icon: Icons.local_drink_outlined),
        ),
        card([
          for (final t in milks)
            row('${_code(t)} (${_milk(t)} milk)',
                '${_l(packing.byMilk[t]!.litres)} L'),
          for (final b in packing.bucketLines)
            row('${_code(b.milkType)} (${b.customerName})',
                '${_l(b.litres)} L'),
          const Divider(),
          row('Total milk', '${_l(packing.totalLitres)} L', bold: true),
        ]),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child:
              SectionHeader('Bottle packing', icon: Icons.inventory_2_outlined),
        ),
        for (final t in packedMilks)
          card([
            Text('${_milk(t)} milk (${_code(t)})',
                style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            if (packing.byMilk[t]!.bottles > 0) ...[
              row('1 L bottles', '${packing.byMilk[t]!.oneLitre}'),
              row('0.5 L bottles', '${packing.byMilk[t]!.halfLitre}'),
            ],
            for (final size in packing.byMilk[t]!.bucketSizes)
              row(BottlePacking.bucketLabel(size, t),
                  '${packing.byMilk[t]!.buckets[size]}'),
          ]),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: SectionHeader('Total bottles', icon: Icons.calculate_outlined),
        ),
        card([
          row('1 L bottles', '${packing.oneLitreBottles}'),
          row('0.5 L bottles', '${packing.halfLitreBottles}'),
          const Divider(),
          row('Total bottles', '${packing.smallBottles}', bold: true),
          if (packing.bucketCount > 0) ...[
            const Divider(),
            row('Total buckets', '${packing.bucketCount}', bold: true),
          ],
        ]),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: FilledButton.icon(
            onPressed: () => _copy(context),
            icon: const Icon(Icons.copy),
            label: const Text('Copy as text'),
          ),
        ),
      ],
    );
  }
}
