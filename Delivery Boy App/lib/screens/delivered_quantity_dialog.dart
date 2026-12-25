import 'package:flutter/material.dart';
import 'package:ssd_shared/ssd_shared.dart';

String _fmt(double q) =>
    q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toString();

/// Asks how many litres the customer really took when it isn't the planned
/// quantity. Pops the litres, or null if cancelled.
class DeliveredQuantityDialog extends StatefulWidget {
  const DeliveredQuantityDialog({
    super.key,
    required this.customerName,
    required this.milkLabel,
    required this.plannedLitres,
  });

  final String customerName;
  final String milkLabel;
  final double plannedLitres;

  /// Above this it is almost certainly a typing mistake (e.g. 15 for 1.5).
  static const double maxLitres = 50;

  @override
  State<DeliveredQuantityDialog> createState() =>
      _DeliveredQuantityDialogState();
}

class _DeliveredQuantityDialogState extends State<DeliveredQuantityDialog> {
  static const _presets = [0.5, 1.0, 1.5, 2.0, 3.0];

  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  /// The most this customer can be given: [DeliveredQuantityDialog.maxLitres],
  /// or twice the plan for a customer who takes a lot.
  double get _max => widget.plannedLitres * 2 > DeliveredQuantityDialog.maxLitres
      ? widget.plannedLitres * 2
      : DeliveredQuantityDialog.maxLitres;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static double? _parse(String? text) =>
      double.tryParse((text ?? '').trim().replaceAll(',', '.'));

  String? _validate(String? text) {
    final litres = _parse(text);
    if (litres == null || !litres.isFinite) return 'Enter the litres given';
    if (litres <= 0) return 'No milk given? Use "Not delivered"';
    if (litres > _max) return 'Too much. Check the quantity';
    return null;
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(_parse(_controller.text));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('How much was given?'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.customerName} · ${widget.milkLabel}\n'
                'Planned: ${_fmt(widget.plannedLitres)} L. '
                'This changes today only.'),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final q in _presets)
                  if (q != widget.plannedLitres)
                    ActionChip(
                      label: Text('${_fmt(q)} L'),
                      onPressed: () => _controller.text = _fmt(q),
                    ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Litres given', suffixText: 'L'),
              validator: _validate,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: _submit, child: const Text('Mark delivered')),
      ],
    );
  }
}
