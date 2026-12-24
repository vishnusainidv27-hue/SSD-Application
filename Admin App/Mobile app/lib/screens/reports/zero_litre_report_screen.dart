import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:ssd_shared/ssd_shared.dart';

import '../../utils/csv_export.dart';
import '../customer_day_screen.dart';

/// Entries marked delivered with 0 L, which are billed as ₹0. They come from
/// skipped entries marked delivered before the quantity was put back
/// automatically. Nothing is changed here by itself: Admin opens each day,
/// checks it and corrects it (which also refreshes that customer's bill).
class ZeroLitreReportScreen extends StatefulWidget {
  const ZeroLitreReportScreen({super.key, required this.firestoreService});

  final FirestoreService firestoreService;

  @override
  State<ZeroLitreReportScreen> createState() => _ZeroLitreReportScreenState();
}

final DateFormat _dateFormat = DateFormat('dd-MMM-yyyy');
String _milkLabel(MilkType t) => t == MilkType.cow ? 'Cow' : 'Buffalo';

class _Row {
  _Row(this.delivery, this.customer);
  final DeliveryModel delivery;
  final CustomerModel? customer;
}

class _ZeroLitreReportScreenState extends State<ZeroLitreReportScreen> {
  late Future<List<_Row>> _rows = _load();
  String _query = '';

  Future<List<_Row>> _load() async {
    final deliveries = await widget.firestoreService.getZeroLitreDelivered();
    if (deliveries.isEmpty) return const [];
    final customers = await widget.firestoreService.getAllCustomers();
    final byId = {for (final c in customers) c.id: c};
    return [for (final d in deliveries) _Row(d, byId[d.customerId])];
  }

  Future<void> _open(CustomerModel customer, DateTime date) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CustomerDayScreen(
        customer: customer,
        date: date,
        authService: AuthService(),
        firestoreService: widget.firestoreService,
      ),
    ));
    if (!mounted) return;
    setState(() => _rows = _load());
  }

  Future<void> _export(List<_Row> rows) => exportCsv(
        context,
        filename: 'delivered_with_0_litres.csv',
        headers: const ['Date', 'Customer', 'Society', 'Slot', 'Milk type'],
        rows: [
          for (final r in rows)
            [
              _dateFormat.format(r.delivery.date),
              r.customer?.name ?? 'Deleted customer',
              r.customer?.societyName ?? '',
              r.delivery.timeSlot.label,
              _milkLabel(r.delivery.milkType),
            ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Delivered with 0 L')),
      body: FutureBuilder<List<_Row>>(
        future: _rows,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const EmptyState(
                icon: Icons.error_outline,
                message: 'Could not load this report.');
          }
          final all = snapshot.data!;
          if (all.isEmpty) {
            return const EmptyState(
                icon: Icons.check_circle_outline,
                message: 'No delivered entries with 0 L.');
          }
          final q = _query.trim().toLowerCase();
          final shown = [
            for (final r in all)
              if (q.isEmpty ||
                  (r.customer?.name.toLowerCase().contains(q) ?? false) ||
                  (r.customer?.societyName.toLowerCase().contains(q) ?? false))
                r,
          ];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('These were billed as ₹0. Tap one, then choose '
                        '"Mark delivered" to put the usual quantity back, or '
                        '"Change quantity" to enter it.'),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      onChanged: (v) => setState(() => _query = v),
                      decoration: const InputDecoration(
                        hintText: 'Search customer or society',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text('${shown.length} of ${all.length} entries'),
                  ],
                ),
              ),
              Expanded(
                child: shown.isEmpty
                    ? const EmptyState(
                        icon: Icons.search_off, message: 'No entries match.')
                    : ListView.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final r = shown[i];
                          final customer = r.customer;
                          return ListTile(
                            title: Text(customer?.name ?? 'Deleted customer'),
                            subtitle: Text(
                                '${_dateFormat.format(r.delivery.date)} · '
                                '${r.delivery.timeSlot.label} · '
                                '${_milkLabel(r.delivery.milkType)}'),
                            trailing: customer == null
                                ? null
                                : const Icon(Icons.chevron_right),
                            onTap: customer == null
                                ? null
                                : () => _open(customer, r.delivery.date),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: FilledButton.icon(
                  onPressed: shown.isEmpty ? null : () => _export(shown),
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Export CSV'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
