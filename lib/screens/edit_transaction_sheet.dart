import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../database/database_helper.dart';
import '../providers/transactions_provider.dart';
import '../utils/app_colors.dart';
import '../utils/currency_format.dart';
import '../utils/money.dart';
import '../utils/snackbars.dart';
import '../widgets/loading_state.dart';
import '../widgets/sheet_header.dart';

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

  late final String _initialSignature = _signatureOf(_lines);

  static String _signatureOf(List<_EditLine> lines) => [
    for (final l in lines) '${l.nameController.text}|${l.quantity}|${l.price}',
  ].join(';');

  bool get _isDirty => _signatureOf(_lines) != _initialSignature;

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
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _attemptClose() async {
    if (!_isDirty) {
      Navigator.pop(context);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your edits to this receipt will not be saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) Navigator.pop(context);
  }

  Future<void> _save() async {
    // DB-06/DB-27: named lines need a price above ₱0 (inline errors show).
    final named = _lines
        .where((line) => line.nameController.text.trim().isNotEmpty)
        .toList();
    if (named.any((line) => line.price <= 0)) {
      final bad = named.firstWhere((line) => line.price <= 0);
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message:
            'Enter a price above ₱0 for "${bad.nameController.text.trim()}"',
      );
      setState(() {});
      return;
    }
    final valid = named;
    if (valid.isEmpty) {
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: 'Add at least one item',
      );
      return;
    }
    final items = [
      for (final line in valid)
        {
          'item_name': line.nameController.text.trim(),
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
    // A-03: snapshot captured inside the edit transaction itself.
    final snapshot = await provider.editTransactionItemsWithSnapshot(
      widget.transaction.id,
      items,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (snapshot == null) {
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
    final postState = postEdit[widget.transaction.id];
    final expectedPaid = (postState?['paid_amount'] as num?)?.toInt();
    final expectedTotal = (postState?['total_amount'] as num?)?.toInt();
    showAutoDismissSnackBar(
      messenger,
      message: 'Receipt updated',
      icon: Icons.check_circle,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          // A-03: conditional restore inside one DB transaction — a payment
          // landing in the Undo window can never be overwritten.
          if (expectedPaid == null || expectedTotal == null) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Receipt changed — undo unavailable.',
            );
            return;
          }
          final restored = await provider.restoreTransactionSnapshotIfUnchanged(
            snapshot,
            expectedPaid: expectedPaid,
            expectedTotal: expectedTotal,
          );
          if (!restored) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Receipt changed — undo unavailable.',
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _attemptClose();
      },
      child: Padding(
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
              SheetHeader(
                icon: Icons.edit_outlined,
                title: 'Edit receipt',
                onClose: _attemptClose,
              ),
              const SizedBox(height: 4),
              Text(
                'Renaming or removing a line changes it on this receipt only.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.of(context).subtleText,
                ),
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
                  child: Text(
                    'This entry is marked as transcribed to your physical book. '
                    'Saving will clear that mark.',
                    style: TextStyle(
                      color: AppColors.of(context).warningForeground,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              for (final line in _lines) _buildLine(line),
              OutlinedButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add line'),
                onPressed: () => setState(
                  () => _lines.add(
                    _EditLine(itemName: '', quantity: 1, price: 0),
                  ),
                ),
              ),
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
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const ButtonSpinner()
                      : const Text('Save changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLine(_EditLine line) {
    final named = line.nameController.text.trim().isNotEmpty;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // DB-27: item names are editable on the receipt.
            TextFormField(
              controller: line.nameController,
              decoration: const InputDecoration(
                labelText: 'Item',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                  tooltip: 'Decrease quantity',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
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
                  tooltip: 'Increase quantity',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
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
                          : (named && line.price <= 0)
                          ? 'Enter a price above ₱0'
                          : null,
                    ),
                    onChanged: (v) {
                      line.price = parseMajorToMinor(v) ?? 0;
                      setState(() {});
                    },
                  ),
                ),
                if (_lines.length > 1)
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20),
                    tooltip: 'Remove line',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    color: Theme.of(context).colorScheme.error,
                    onPressed: () {
                      line.dispose();
                      setState(() => _lines.remove(line));
                    },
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
  final TextEditingController nameController;
  int quantity;
  int price;
  final TextEditingController priceController;

  _EditLine({
    required String itemName,
    required this.quantity,
    required this.price,
  }) : nameController = TextEditingController(text: itemName),
       priceController = TextEditingController(text: formatMinorPlain(price));

  void dispose() {
    nameController.dispose();
    priceController.dispose();
  }
}
