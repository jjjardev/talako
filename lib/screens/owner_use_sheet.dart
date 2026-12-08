import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/item.dart';
import '../models/stock_enums.dart';
import '../providers/inventory_provider.dart';
import '../providers/transactions_provider.dart';
import '../utils/app_colors.dart';
import '../utils/currency_format.dart';
import '../utils/snackbars.dart';
import '../utils/money.dart';
import '../widgets/loading_state.dart';
import '../widgets/sheet_header.dart';

/// Quick-action sheet for logging personal consumption.
class OwnerUseSheet extends StatefulWidget {
  const OwnerUseSheet({super.key});

  @override
  State<OwnerUseSheet> createState() => _OwnerUseSheetState();
}

class _OwnerUseSheetState extends State<OwnerUseSheet> {
  int? _selectedItemId;
  late final TextEditingController _value = TextEditingController();
  int _qty = 1;
  bool _saving = false;
  bool _valueEdited = false;

  bool get _isDirty =>
      _selectedItemId != null || _value.text.isNotEmpty || _qty > 1;

  @override
  void initState() {
    super.initState();
    // B-08: items may not be loaded yet when opened from Settings first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<InventoryProvider>().loadInventory();
    });
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<bool> _confirmDiscard() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this entry?'),
        content: const Text('The personal use entry will not be saved.'),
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
    return confirmed == true;
  }

  Future<void> _attemptClose() async {
    if (!_isDirty) {
      Navigator.pop(context);
      return;
    }
    if (await _confirmDiscard() && mounted) Navigator.pop(context);
  }

  Item? _itemByName(InventoryProvider inv, String name) {
    final key = name.trim().toLowerCase();
    for (final i in inv.items) {
      if (i.name.toLowerCase() == key) return i;
    }
    return null;
  }

  Future<void> _save() async {
    if (_selectedItemId == null) {
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: 'Pick an item from the list',
      );
      return;
    }
    final unit = parseMajorToMinor(_value.text.trim()) ?? 0;
    if (unit <= 0) {
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: 'Enter the price per item',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final inv = context.read<InventoryProvider>();
      final txnProvider = context.read<TransactionsProvider>();
      final item = inv.itemById(_selectedItemId!);
      if (item == null) {
        if (mounted) {
          showAutoDismissSnackBar(
            ScaffoldMessenger.of(context),
            message: 'That item no longer exists. Please pick again.',
          );
        }
        return;
      }
      final total = unit * _qty;
      final txnId = await inv.recordOwnerUse([
        {
          'item_name': item.name,
          'quantity': _qty,
          'price': unit,
          'subtotal': total,
        },
      ]);
      if (!mounted) return;
      if (txnId == null) {
        showAutoDismissSnackBar(
          ScaffoldMessenger.of(context),
          message: 'Failed to record — please try again.',
        );
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      showAutoDismissSnackBar(
        messenger,
        message: 'Personal use recorded (${formatCurrency(total)})',
        icon: Icons.check_circle,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            messenger.clearSnackBars();
            final removed = await txnProvider.deleteTransactionIfUnchanged(
              txnId,
              0,
            );
            if (!removed) {
              showAutoDismissSnackBar(
                messenger,
                message: 'Entry changed — undo unavailable.',
              );
            }
          },
        ),
      );
    } finally {
      // B-12: never leave the button stuck saving.
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final available = inv.items
        .where((i) => i.stockStatus != StockStatus.cold)
        .toList();
    final unit = parseMajorToMinor(_value.text) ?? 0;
    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard()) {
          if (context.mounted) Navigator.pop(context);
        }
      },
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          left: 16,
          right: 16,
          top: 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                icon: Icons.takeout_dining_outlined,
                title: 'Personal use',
                onClose: _attemptClose,
              ),
              const SizedBox(height: 4),
              Text(
                'Logged separately — never counts as sales or debt.',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.of(context).subtleText,
                ),
              ),
              const SizedBox(height: 12),
              // DB-25: searchable Autocomplete instead of a long dropdown.
              Autocomplete<String>(
                optionsBuilder: (textEditingValue) {
                  if (textEditingValue.text.isEmpty) {
                    return available.map((i) => i.name);
                  }
                  final q = textEditingValue.text.toLowerCase();
                  return available
                      .where((i) => i.name.toLowerCase().contains(q))
                      .map((i) => i.name);
                },
                fieldViewBuilder:
                    (context, controller, focusNode, onSubmitted) {
                      return TextFormField(
                        controller: controller,
                        focusNode: focusNode,
                        decoration: const InputDecoration(
                          labelText: 'Item',
                          hintText: 'Search shelf items...',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.search, size: 20),
                        ),
                      );
                    },
                onSelected: (name) {
                  final item = _itemByName(inv, name);
                  setState(() {
                    _selectedItemId = item?.id;
                    // Reset to the picked item's price unless the user
                    // manually edited the value since the last selection.
                    if (item != null && !_valueEdited) {
                      _value.text = formatMinorPlain(item.price);
                    }
                    _valueEdited = false;
                  });
                },
              ),
              if (available.isEmpty && !inv.isLoading) ...[
                const SizedBox(height: 8),
                Text(
                  'No shelf items yet — add items on the Stock tab first.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.of(context).subtleText,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Qty', style: TextStyle(fontSize: 14)),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    tooltip: 'Decrease quantity',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                  ),
                  Text(
                    '$_qty',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    tooltip: 'Increase quantity',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => setState(() => _qty++),
                  ),
                  const Spacer(),
                  Text(
                    'Total: ${formatCurrency(unit * _qty)}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _value,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Price per item (₱)',
                  prefixText: '₱ ',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_selectedItemId != null) _valueEdited = true;
                  setState(() {});
                },
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const ButtonSpinner()
                      : const Text('Record Personal Use'),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
