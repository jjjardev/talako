import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/item.dart';
import '../models/stock_enums.dart';
import '../providers/inventory_provider.dart';
import '../utils/currency_format.dart';

class ShoppingListScreen extends StatelessWidget {
  const ShoppingListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final items = inv.shoppingList;

    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.shopping_basket_outlined,
              size: 64,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 16),
            Text(
              'Nothing needed right now.\nMark items Low or Out on your Shelf scan\nand they will show up here.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: Colors.grey.shade500),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.teal),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Refresh shelf'),
              onPressed: () =>
                  context.read<InventoryProvider>().loadInventory(),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => context.read<InventoryProvider>().loadInventory(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          if (items.isNotEmpty) ...[
            _sectionHeader('Running Low / Out of Stock', Icons.storefront),
            for (final item in items)
              _RestockRow(
                item: item,
                statusLabel: item.stockStatus.label,
                statusColor: item.stockStatus.color,
              ),
          ],

          if (items.isNotEmpty) ...[
            const SizedBox(height: 12),
            Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.teal),
                icon: const Icon(Icons.done_all, size: 18),
                label: Text('Restock all (${items.length})'),
                onPressed: () async {
                  final count = items.length;
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('Restock all $count item(s)?'),
                      content: const Text(
                        'Every low or out-of-stock item will be marked Well Stocked.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Restock all'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true || !context.mounted) return;
                  final ids = items.map((i) => i.id!).toList();
                  await context.read<InventoryProvider>().restock(ids);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          '$count item(s) restocked — all now Well Stocked',
                        ),
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  }
                },
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.share, size: 18),
                label: const Text('Share List'),
                onPressed: () => shareShoppingList(inv),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.teal),
          const SizedBox(width: 6),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

/// Shared with StockHomeScreen's AppBar so it is reachable from any state.
void shareShoppingList(InventoryProvider inv) {
  final items = inv.shoppingList;
  final now = DateTime.now();
  final dateStr = DateFormat('MMM dd, yyyy').format(now);
  final buffer = StringBuffer(
    'SHOPPING LIST — $dateStr (${items.length} items)\n',
  );
  buffer.writeln('==============');
  if (items.isNotEmpty) {
    buffer.writeln();
    for (final i in items) {
      final pricePart = i.usageType == UsageType.ingredientOnly
          ? ''
          : ' — ${formatCurrency(i.price)}';
      buffer.writeln('- ${i.name}$pricePart (${i.stockStatus.label})');
    }
  } else {
    buffer.writeln('\nNothing needed — all well stocked.');
  }
  Share.share(buffer.toString(), subject: 'TalaKo Shopping List ($dateStr)');
}

class _RestockRow extends StatefulWidget {
  final Item item;
  final String statusLabel;
  final Color statusColor;

  const _RestockRow({
    required this.item,
    required this.statusLabel,
    required this.statusColor,
  });

  @override
  State<_RestockRow> createState() => _RestockRowState();
}

class _RestockRowState extends State<_RestockRow> {
  bool _bought = false;

  Future<void> _markBought(bool? value) async {
    setState(() => _bought = value ?? false);
    if (!_bought) return;
    await context.read<InventoryProvider>().restock([widget.item.id!]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${widget.item.name} marked as bought'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final notes = widget.item.notes;
    return CheckboxListTile(
      value: _bought,
      onChanged: _markBought,
      controlAffinity: ListTileControlAffinity.leading,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text(
        widget.item.name,
        style: TextStyle(
          decoration: _bought ? TextDecoration.lineThrough : null,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 9, color: widget.statusColor),
              const SizedBox(width: 4),
              Text(
                widget.statusLabel,
                style: TextStyle(
                  fontSize: 12,
                  color: widget.statusColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (notes != null && notes.isNotEmpty)
            Text(
              notes,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
        ],
      ),
    );
  }
}
