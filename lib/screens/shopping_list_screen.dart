import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/item.dart';
import '../models/stock_enums.dart';
import '../providers/inventory_provider.dart';
import '../utils/app_colors.dart';
import '../utils/currency_format.dart';
import '../utils/snackbars.dart';
import '../widgets/empty_state.dart';

class ShoppingListScreen extends StatelessWidget {
  /// Switches back to the Shelf segment (DB-22 empty-state CTA).
  final VoidCallback? onGoToShelf;

  const ShoppingListScreen({super.key, this.onGoToShelf});

  @override
  Widget build(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final items = inv.shoppingList;

    if (items.isEmpty) {
      return EmptyState(
        icon: Icons.shopping_basket_outlined,
        message:
            'Nothing needed right now.\nMark items Low or Out on your Shelf scan\nand they will show up here.',
        actionLabel: 'Go to Shelf scan',
        actionIcon: Icons.storefront,
        onAction:
            onGoToShelf ??
            () => context.read<InventoryProvider>().loadInventory(),
        secondaryAction: onGoToShelf == null
            ? null
            : TextButton.icon(
                onPressed: () =>
                    context.read<InventoryProvider>().loadInventory(),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Refresh shelf'),
              ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => context.read<InventoryProvider>().loadInventory(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
              children: [
                _sectionHeader(
                  context,
                  'Running Low / Out of Stock',
                  Icons.storefront,
                ),
                for (final item in items)
                  _RestockRow(
                    item: item,
                    statusLabel: item.stockStatus.label,
                    statusColor: item.stockStatus
                        .colors(AppColors.of(context))
                        .foreground,
                  ),
              ],
            ),
          ),
        ),
        // DB-30: actions pinned in the thumb zone, always visible.
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.share, size: 18),
                      label: const Text('Share List'),
                      onPressed: () => shareShoppingList(inv),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.done_all, size: 18),
                      label: Text('Restock all (${items.length})'),
                      onPressed: () => _restockAll(context, inv, items),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _restockAll(
    BuildContext context,
    InventoryProvider inv,
    List<Item> items,
  ) async {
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
    final messenger = ScaffoldMessenger.of(context);
    final ids = items.map((i) => i.id!).toList();
    final snapshot = await inv.statusSnapshot(ids);
    final ok = await inv.restock(ids);
    if (!context.mounted) return;
    if (!ok) {
      showAutoDismissSnackBar(
        messenger,
        message: 'Could not restock all items. Please try again.',
      );
      return;
    }
    HapticFeedback.selectionClick();
    showAutoDismissSnackBar(
      messenger,
      message: '$count item(s) restocked — all now Well Stocked',
      icon: Icons.check_circle,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          await inv.restoreItemStatuses(snapshot);
        },
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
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

/// Shared with the Stock tab FAB so it is reachable from any state.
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
    if (!(value ?? false)) {
      setState(() => _bought = false);
      return;
    }
    setState(() => _bought = true);
    final inv = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final snapshot = await inv.statusSnapshot([widget.item.id!]);
    final ok = await inv.restock([widget.item.id!]);
    if (!mounted) return;
    if (!ok) {
      setState(() => _bought = false);
      showAutoDismissSnackBar(
        messenger,
        message: 'Could not mark ${widget.item.name} as bought.',
      );
      return;
    }
    // DB-18: bought rows stay recoverable via Undo.
    showAutoDismissSnackBar(
      messenger,
      message: '${widget.item.name} marked as bought',
      icon: Icons.check_circle,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          await inv.restoreItemStatuses(snapshot);
        },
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
              style: TextStyle(
                fontSize: 12,
                color: AppColors.of(context).subtleText,
              ),
            ),
        ],
      ),
    );
  }
}
