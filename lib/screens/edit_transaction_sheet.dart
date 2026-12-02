import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../database/database_helper.dart';
import '../providers/transactions_provider.dart';
import '../utils/app_colors.dart';
import '../utils/currency_format.dart';
import '../utils/money.dart';
import '../utils/snackbars.dart';

class EditTransactionSheet extends StatefulWidget {
  final ActiveTransaction transaction;

  const EditTransactionSheet({super.key, required this.transaction});

  @override
  State<EditTransactionSheet> createState() => _EditTransactionSheetState();
}

class _EditTransactionSheetState extends State<EditTransactionSheet> {
  late final List<_EditLine> _lines = [
    for (final item in widget.transaction.items)
      _EditLine(
        itemName: item.itemName,
        quantity: item.quantity,
        price: item.price,
      ),
  ];
  bool _saving = false;

  bool get _wasTranscribed => widget.transaction.transcribedToBook;

  int get _total {
    var sum = 0;
    for (final line in _lines) {
      sum += line.quantity * line.price;
    }
    return sum;
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.priceController.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_lines.any((line) => line.price < 0)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Price cannot be negative')));
      return;
    }
    final valid = _lines
        .where((line) => line.itemName.trim().isNotEmpty && line.price >= 0)
        .toList();
    if (valid.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Add at least one item')));
      return;
    }
    final items = [
      for (final line in valid)
        {
          'item_name': line.itemName.trim(),
          'quantity': line.quantity,
          'price': line.price,
          'subtotal': line.quantity * line.price,
        },
    ];

    // Changing the total below the amount already collected used to silently
    // discard money. Keep the payment intact, but warn and offer a full undo.
    final excess = await DatabaseHelper.instance.editTransactionItemsPreview(
      widget.transaction.id,
      items,
    );
    if (excess > 0) {
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Receipt total is lower than the amount paid'),
          content: Text(
            '${formatCurrency(excess)} was already collected on '
            'this receipt. It will be kept as an overpayment, so no money is '
            'lost. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (!mounted) return;

    setState(() => _saving = true);
    final provider = context.read<TransactionsProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final snapshot = await DatabaseHelper.instance.snapshotTransaction(
      widget.transaction.id,
    );
    final success = await provider.editTransactionItems(
      widget.transaction.id,
      items,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!success) {
      showAutoDismissSnackBar(
        messenger,
        message: 'Could not update the receipt. Please try again.',
      );
      return;
    }
    Navigator.pop(context);
    final postEdit = await DatabaseHelper.instance.getPaymentStates([
      widget.transaction.id,
    ]);
    showAutoDismissSnackBar(
      messenger,
      message: 'Receipt updated',
      action: snapshot == null
          ? null
          : SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                messenger.clearSnackBars();
                // Only restore if the receipt still has the exact state this
                // edit produced; a payment in the window must not be erased.
                final current = await DatabaseHelper.instance.getPaymentStates([
                  widget.transaction.id,
                ]);
                final expected = postEdit[widget.transaction.id];
                final now = current[widget.transaction.id];
                if (expected == null ||
                    now == null ||
                    expected['paid_amount'] != now['paid_amount'] ||
                    expected['total_amount'] != now['total_amount']) {
                  showAutoDismissSnackBar(
                    messenger,
                    message: 'Receipt changed — undo unavailable.',
                  );
                  return;
                }
                final restored = await provider.restoreTransactionSnapshot(
                  snapshot,
                );
                if (!restored) {
                  showAutoDismissSnackBar(
                    messenger,
                    message: 'Undo failed. Please try again.',
                  );
                }
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.edit_outlined, size: 20, color: Colors.teal),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Edit receipt',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            if (_wasTranscribed) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.of(context).warningSurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.of(
                      context,
                    ).warningForeground.withValues(alpha: 0.4),
                  ),
                ),
                child: const Text(
                  'This entry is marked as transcribed to your physical book. '
                  'Saving will clear that mark.',
                  style: TextStyle(color: Colors.deepOrange),
                ),
              ),
            ],
            const SizedBox(height: 12),
            for (final line in _lines) _buildLine(line),
            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total:',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text(
                  formatCurrency(_total),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.teal,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.teal),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Save changes'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLine(_EditLine line) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              line.itemName,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                  onPressed: line.quantity > 1
                      ? () => setState(() => line.quantity--)
                      : null,
                ),
                Text(
                  '${line.quantity}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                  onPressed: () => setState(() => line.quantity++),
                ),
                const Spacer(),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: line.priceController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Price (₱)',
                      prefixText: '₱ ',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      errorText: line.price < 0
                          ? 'Price cannot be negative'
                          : null,
                    ),
                    onChanged: (v) {
                      line.price = parseMajorToMinor(v) ?? 0;
                      setState(() {});
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EditLine {
  final String itemName;
  int quantity;
  int price;
  final TextEditingController priceController;

  _EditLine({
    required this.itemName,
    required this.quantity,
    required this.price,
  }) : priceController = TextEditingController(text: formatMinorPlain(price));
}
