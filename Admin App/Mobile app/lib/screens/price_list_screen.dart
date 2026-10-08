import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

/// Admin's price list (Requirements §4.5): the current rate per milk type —
/// possibly several independently-priced grades of it (e.g. "Standard" and
/// "Premium" cow milk) — a way to set a new rate for a grade from a given
/// date (the previous rate is closed the day before, never overwritten), a
/// way to add a brand-new grade, and the full price history for audit.
///
/// Grades are an Admin-only concept: a customer's app never shows anything
/// beyond "Cow"/"Buffalo" milk. See [AddEditCustomerScreen] for where Admin
/// assigns a customer to one of the grades set up here.
class PriceListScreen extends StatefulWidget {
  const PriceListScreen({
    super.key,
    required this.authService,
    required this.pricingService,
    required this.firestoreService,
  });

  final AuthService authService;
  final PricingService pricingService;
  final FirestoreService firestoreService;

  @override
  State<PriceListScreen> createState() => _PriceListScreenState();
}

final DateFormat _dateFormat = DateFormat('dd-MMM-yyyy');
final NumberFormat _rateFormat = NumberFormat('#,##0.00');

String _milkLabel(MilkType t) => t == MilkType.cow ? 'Cow milk' : 'Buffalo milk';

class _PriceListScreenState extends State<PriceListScreen> {
  late final Stream<List<PriceModel>> _prices =
      widget.pricingService.watchPrices();

  List<String> _gradesFor(MilkType type, List<PriceModel> prices) {
    final grades = PricingService.gradesFromPriceList(type, prices);
    return grades.isEmpty ? [PriceModel.defaultGrade] : grades;
  }

  Future<void> _setNewRate(MilkType type, String grade, PriceModel? current) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SetRateDialog(
        milkType: type,
        grade: grade,
        current: current,
        authService: widget.authService,
        pricingService: widget.pricingService,
        firestoreService: widget.firestoreService,
      ),
    );
    if (saved == true && mounted) {
      final suffix = grade == PriceModel.defaultGrade ? '' : ' ($grade)';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('${_milkLabel(type)}$suffix rate updated.')));
    }
  }

  Future<void> _addGrade(MilkType type, List<String> existingGrades) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SetRateDialog(
        milkType: type,
        grade: null,
        existingGrades: existingGrades,
        current: null,
        authService: widget.authService,
        pricingService: widget.pricingService,
        firestoreService: widget.firestoreService,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('New ${_milkLabel(type).toLowerCase()} grade added.')));
    }
  }

  Widget _gradeCard(MilkType type, String grade, List<PriceModel> prices) {
    final theme = Theme.of(context);
    final mine = prices.where((p) => p.milkType == type && p.grade == grade).toList();
    final current = mine.isEmpty ? null : mine.first; // watchPrices sorts newest-first
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(grade, style: theme.textTheme.titleMedium),
                      if (grade == PriceModel.defaultGrade) ...[
                        const SizedBox(width: 6),
                        Text('(default)', style: theme.textTheme.bodySmall),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (current == null)
                    const Text('No rate set yet')
                  else ...[
                    Text(
                      '₹${_rateFormat.format(current.ratePerLitre)} / litre',
                      style: theme.textTheme.headlineSmall,
                    ),
                    Text('since ${_dateFormat.format(current.effectiveFrom)}'),
                  ],
                ],
              ),
            ),
            FilledButton.tonal(
              onPressed: () => _setNewRate(type, grade, current),
              child: Text(current == null ? 'Set rate' : 'New rate'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _milkTypeSection(MilkType type, List<PriceModel> prices) {
    final grades = _gradesFor(type, prices);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(_milkLabel(type), icon: Icons.local_drink_outlined, topGap: type != MilkType.values.first),
        for (final grade in grades) _gradeCard(type, grade, prices),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _addGrade(type, grades),
            icon: const Icon(Icons.add),
            label: const Text('Add a grade'),
          ),
        ),
      ],
    );
  }

  Widget _history(List<PriceModel> prices) {
    if (prices.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('No price history yet.'),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(label: Text('Milk')),
          DataColumn(label: Text('Grade')),
          DataColumn(label: Text('Rate / L'), numeric: true),
          DataColumn(label: Text('Effective from')),
          DataColumn(label: Text('Effective to')),
          DataColumn(label: Text('Changed by')),
          DataColumn(label: Text('Changed on')),
        ],
        rows: [
          for (final p in prices)
            DataRow(cells: [
              DataCell(Text(_milkLabel(p.milkType))),
              DataCell(Text(p.grade)),
              DataCell(Text('₹${_rateFormat.format(p.ratePerLitre)}')),
              DataCell(Text(_dateFormat.format(p.effectiveFrom))),
              DataCell(Text(p.effectiveTo == null
                  ? 'Current'
                  : _dateFormat.format(p.effectiveTo!))),
              DataCell(Text(p.changedByName.isEmpty ? '—' : p.changedByName)),
              DataCell(Text(p.changedAt == null
                  ? '—'
                  : _dateFormat.format(p.changedAt!))),
            ]),
        ],
      ),
    );
  }

  Future<void> _repriceZero() async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
        const SnackBar(content: Text('Checking prices and deliveries…')));
    try {
      // Order matters: close any duplicate "current" price record first, so
      // the re-pricing step below looks prices up against a clean history.
      final deduped = await widget.pricingService.closeDuplicateOpenPrices();
      final fixed = await DeliveryPlanningService(
        firestoreService: widget.firestoreService,
        pricingService: widget.pricingService,
      ).repriceZeroRateDeliveries();
      // A fixed delivery can change what an already-generated bill owes, so
      // bills (and the reports that read them) are brought up to date too.
      final rebilled = await widget.pricingService.regenerateAllBills();
      final message = StringBuffer();
      if (deduped > 0) {
        message.write('Closed $deduped duplicate price '
            '${deduped == 1 ? 'record' : 'records'}. ');
      }
      message.write(fixed == 0
          ? 'No deliveries needed re-pricing. '
          : 'Re-priced $fixed ${fixed == 1 ? 'delivery' : 'deliveries'}. ');
      message.write('Checked $rebilled ${rebilled == 1 ? 'bill' : 'bills'}.');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message.toString())));
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text('Could not fix prices. Check your connection.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Prices'),
        actions: [
          IconButton(
            tooltip: 'Fix deliveries priced at 0',
            icon: const Icon(Icons.build_circle_outlined),
            onPressed: _repriceZero,
          ),
        ],
      ),
      body: StreamBuilder<List<PriceModel>>(
        stream: _prices,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load prices. Check your connection.',
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final prices = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final type in MilkType.values) _milkTypeSection(type, prices),
              const SectionHeader('Price history', icon: Icons.history, topGap: true),
              _history(prices),
            ],
          );
        },
      ),
    );
  }
}

class _SetRateDialog extends StatefulWidget {
  const _SetRateDialog({
    required this.milkType,
    required this.grade, // null => creating a brand-new grade
    this.existingGrades = const [],
    required this.current,
    required this.authService,
    required this.pricingService,
    required this.firestoreService,
  });

  final MilkType milkType;
  final String? grade;
  final List<String> existingGrades;
  final PriceModel? current;
  final AuthService authService;
  final PricingService pricingService;
  final FirestoreService firestoreService;

  @override
  State<_SetRateDialog> createState() => _SetRateDialogState();
}

class _SetRateDialogState extends State<_SetRateDialog> {
  final _formKey = GlobalKey<FormState>();
  final _rateController = TextEditingController();
  late final _gradeController = TextEditingController();
  DateTime _from = DateUtils.dateOnly(DateTime.now());
  bool _saving = false;
  String? _error;

  bool get _isNewGrade => widget.grade == null;

  @override
  void dispose() {
    _rateController.dispose();
    _gradeController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final first = widget.current == null
        ? DateTime(today.year - 1)
        : widget.current!.effectiveFrom.add(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: _from.isBefore(first) ? first : _from,
      firstDate: first,
      lastDate: DateTime(today.year + 2),
    );
    if (picked != null) setState(() => _from = picked);
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    final grade = widget.grade ?? _gradeController.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final rate = double.parse(_rateController.text.trim());
      await widget.pricingService.setNewRate(
        milkType: widget.milkType,
        grade: grade,
        ratePerLitre: rate,
        effectiveFrom: _from,
        changedBy: widget.authService.currentUserId ?? '',
        changedByName: await widget.authService.currentUserName(),
      );
      unawaited(_notifyCustomers(rate, grade));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on PricingException catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail('Could not save the rate. Check your connection and try again.');
    }
  }

  /// Tells every active customer subscribed to this exact milk type + grade
  /// about the new rate (Requirements §4.10) — precise now that a milk type
  /// can have several independently-priced grades, so a rate change for one
  /// grade never misleads customers on another. Best-effort: a failure here
  /// shouldn't block the price change itself, which already saved
  /// successfully.
  Future<void> _notifyCustomers(double rate, String grade) async {
    try {
      final subscribedIds =
          await widget.firestoreService.customerIdsForGrade(widget.milkType, grade);
      if (subscribedIds.isEmpty) return;
      final customers = await widget.firestoreService.getAllCustomers();
      final activeIds = {for (final c in customers) if (c.active) c.id};
      final targets = subscribedIds.where(activeIds.contains).toList();
      if (targets.isEmpty) return;
      final gradeSuffix = grade == PriceModel.defaultGrade ? '' : ' ($grade)';
      await widget.firestoreService.notifyMany(
        targetUserRefs: targets,
        type: 'priceChanged',
        message: '${_milkLabel(widget.milkType)}$gradeSuffix is now '
            '₹${_rateFormat.format(rate)} / litre from ${_dateFormat.format(_from)}.',
      );
    } catch (_) {
      // Silent — see doc comment.
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final backdated = _from.isBefore(today);
    final current = widget.current;
    final title = _isNewGrade
        ? 'New ${_milkLabel(widget.milkType).toLowerCase()} grade'
        : 'New ${_milkLabel(widget.milkType).toLowerCase()} rate — ${widget.grade}';

    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_isNewGrade) ...[
                TextFormField(
                  controller: _gradeController,
                  enabled: !_saving,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Grade name',
                    hintText: 'e.g. Premium, A2, Toned',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final name = v?.trim() ?? '';
                    if (name.isEmpty) return 'Enter a grade name';
                    final clash = widget.existingGrades
                        .any((g) => g.toLowerCase() == name.toLowerCase());
                    return clash ? 'This grade already exists' : null;
                  },
                ),
                const SizedBox(height: 16),
              ],
              if (current != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Current: ₹${_rateFormat.format(current.ratePerLitre)} / L '
                    'since ${_dateFormat.format(current.effectiveFrom)}. It will '
                    'end the day before the new rate starts.',
                  ),
                ),
              TextFormField(
                controller: _rateController,
                enabled: !_saving,
                autofocus: !_isNewGrade,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Rate per litre (₹)',
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  final rate = double.tryParse(v?.trim() ?? '');
                  return (rate == null || rate <= 0)
                      ? 'Enter a rate above 0'
                      : null;
                },
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickDate,
                icon: const Icon(Icons.event),
                label: Text('Effective from ${_dateFormat.format(_from)}'),
              ),
              if (backdated) ...[
                const SizedBox(height: 8),
                Text(
                  'This date is in the past, so it will apply to those days '
                  'when a bill is generated.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}
