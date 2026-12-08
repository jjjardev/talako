import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/stock_enums.dart';
import '../providers/inventory_provider.dart';
import '../utils/app_colors.dart';
import '../utils/money.dart';
import '../utils/snackbars.dart';
import '../widgets/loading_state.dart';
import '../widgets/sheet_header.dart';

class AddItemSheet extends StatefulWidget {
  const AddItemSheet({super.key});

  @override
  State<AddItemSheet> createState() => _AddItemSheetState();
}

class _AddItemSheetState extends State<AddItemSheet> {
  final _nameController = TextEditingController();
  final _priceController = TextEditingController();
  UsageType _usageType = UsageType.retailOnly;
  StockStatus _stockStatus = StockStatus.wellStocked;
  bool _saving = false;
  String? _nameError;
  String? _priceError;

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    final price = parseMajorToMinor(_priceController.text.trim()) ?? 0;
    if (name.isEmpty) {
      setState(() => _nameError = 'Enter item name');
      return;
    }
    // DB-26: ingredients have no selling price; everyone else needs > ₱0.
    if (_usageType != UsageType.ingredientOnly && price <= 0) {
      setState(() => _priceError = 'Enter a selling price above ₱0');
      return;
    }
    setState(() {
      _saving = true;
      _nameError = null;
      _priceError = null;
    });
    final error = await context.read<InventoryProvider>().addItem(
      name: name,
      price: _usageType == UsageType.ingredientOnly ? 0 : price,
      usageType: _usageType,
      stockStatus: _stockStatus,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      if (error.contains('already exists')) {
        setState(() => _nameError = error);
      } else {
        showAutoDismissSnackBar(ScaffoldMessenger.of(context), message: error);
      }
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final subtle = AppColors.of(context).subtleText;
    return Padding(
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
              icon: Icons.add_circle_outline,
              title: 'Add Item',
              onClose: () => Navigator.pop(context),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Item name',
                border: const OutlineInputBorder(),
                errorText: _nameError,
              ),
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            const SizedBox(height: 12),
            if (_usageType == UsageType.ingredientOnly)
              Text(
                'Ingredient — no selling price needed.',
                style: TextStyle(fontSize: 13, color: subtle),
              )
            else
              TextField(
                controller: _priceController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Selling Price (₱)',
                  prefixText: '₱ ',
                  border: const OutlineInputBorder(),
                  errorText: _priceError,
                ),
                onChanged: (_) {
                  if (_priceError != null) {
                    setState(() => _priceError = null);
                  }
                },
              ),
            const SizedBox(height: 12),
            // B-18/DA-23: same 3-way control as the editor, with captions.
            SegmentedButton<UsageType>(
              segments: const [
                ButtonSegment(
                  value: UsageType.retailOnly,
                  label: Text('Retail'),
                  icon: Icon(Icons.storefront_outlined, size: 18),
                ),
                ButtonSegment(
                  value: UsageType.ingredientOnly,
                  label: Text('Ingredient'),
                  icon: Icon(Icons.soup_kitchen_outlined, size: 18),
                ),
                ButtonSegment(
                  value: UsageType.both,
                  label: Text('Both'),
                  icon: Icon(Icons.restaurant_menu, size: 18),
                ),
              ],
              selected: {_usageType},
              onSelectionChanged: (s) => setState(() => _usageType = s.first),
            ),
            const SizedBox(height: 4),
            Text(switch (_usageType) {
              UsageType.retailOnly => 'Sold directly to customers',
              UsageType.ingredientOnly => 'Used to prepare other items',
              UsageType.both => 'Sold directly and used in prep',
            }, style: TextStyle(fontSize: 12, color: subtle)),
            const SizedBox(height: 12),
            Row(
              children: [
                const SizedBox(
                  width: 92,
                  child: Text('Shelf:', style: TextStyle(fontSize: 13)),
                ),
                Expanded(
                  child: SegmentedButton<StockStatus>(
                    segments: const [
                      ButtonSegment(
                        value: StockStatus.wellStocked,
                        label: Text('Well'),
                      ),
                      ButtonSegment(
                        value: StockStatus.runningLow,
                        label: Text('Low'),
                      ),
                      ButtonSegment(
                        value: StockStatus.outOfStock,
                        label: Text('Out'),
                      ),
                    ],
                    selected: {_stockStatus},
                    onSelectionChanged: (s) =>
                        setState(() => _stockStatus = s.first),
                    showSelectedIcon: false,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const ButtonSpinner()
                    : const Text('Save Item'),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
