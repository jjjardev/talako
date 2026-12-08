import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../models/item.dart';
import '../models/stock_enums.dart';
import '../providers/inventory_provider.dart';
import '../utils/app_colors.dart';
import '../utils/currency_format.dart';
import '../utils/money.dart';
import '../utils/snackbars.dart';
import '../widgets/alphabet_strip.dart';
import '../widgets/empty_state.dart';
import '../widgets/loading_state.dart';
import '../widgets/sheet_header.dart';
import 'add_item_sheet.dart';

class StockWatchScreen extends StatefulWidget {
  const StockWatchScreen({super.key});

  @override
  State<StockWatchScreen> createState() => _StockWatchScreenState();
}

class _StockWatchScreenState extends State<StockWatchScreen> {
  final ScrollController _scroll = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<InventoryProvider>().loadInventory();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<InventoryProvider>(
      builder: (context, inv, _) {
        final items = inv.filteredItems;
        final showAzStrip =
            true; // always show A-Z for findability, even in urgent
        final lowOutCount = inv.shoppingList.length;
        final coldCount = inv.items
            .where((i) => i.stockStatus == StockStatus.cold)
            .length;
        final collapsedFilters = [
          StockFilter.all,
          StockFilter.lowOrOut,
          StockFilter.cold,
        ];
        return Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      children: [
                        for (final f in collapsedFilters)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(switch (f) {
                                StockFilter.all => 'All',
                                StockFilter.lowOrOut =>
                                  'Low / Out ($lowOutCount)',
                                StockFilter.cold => 'Archived ($coldCount)',
                                _ => 'Retail',
                              }),
                              selected: inv.filter == f,
                              onSelected: (_) => inv.setFilter(f),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                PopupMenuButton<StockFilter>(
                  tooltip: 'More filters',
                  icon: Icon(
                    Icons.filter_alt_outlined,
                    color:
                        inv.filter == StockFilter.retail ||
                            inv.filter == StockFilter.ingredients
                        ? Colors.teal.shade700
                        : null,
                  ),
                  onSelected: inv.setFilter,
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: StockFilter.retail,
                      child: Text('Retail items'),
                    ),
                    PopupMenuItem(
                      value: StockFilter.ingredients,
                      child: Text('Ingredients'),
                    ),
                  ],
                ),
                Tooltip(
                  message: inv.sort == ShelfSort.alpha
                      ? 'Sorted: A to Z'
                      : 'Sorted: urgent first',
                  child: IconButton(
                    tooltip: 'Toggle sort',
                    onPressed: () => context.read<InventoryProvider>().setSort(
                      inv.sort == ShelfSort.alpha
                          ? ShelfSort.urgent
                          : ShelfSort.alpha,
                    ),
                    icon: Icon(
                      inv.sort == ShelfSort.alpha
                          ? Icons.sort_by_alpha
                          : Icons.low_priority,
                      color: Colors.teal.shade700,
                    ),
                  ),
                ),
              ],
            ),
            // DB-20: shelf search (name contains).
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Search shelf items...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: inv.query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            inv.setQuery('');
                          },
                        ),
                  isDense: true,
                ),
                onChanged: inv.setQuery,
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? _emptyState(inv)
                  : RefreshIndicator(
                      onRefresh: () => inv.loadInventory(),
                      child: LayoutBuilder(
                        builder: (context, cons) {
                          final sorted = items;
                          // B-17: strip stays available in urgent sort too
                          // (first occurrence in display order).
                          final offsets = AlphabetStrip.letterOffsets(
                            sorted.map((i) => i.name).toList(),
                          );
                          // DB-28: taller cards at large text scales.
                          final scaler = MediaQuery.textScalerOf(
                            context,
                          ).scale(1);
                          final aspect = scaler > 1.3
                              ? 0.72
                              : scaler > 1.15
                              ? 0.85
                              : 0.95;
                          return Stack(
                            children: [
                              GridView.builder(
                                controller: _scroll,
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  4,
                                  32,
                                  90,
                                ),
                                gridDelegate:
                                    SliverGridDelegateWithMaxCrossAxisExtent(
                                      maxCrossAxisExtent: 145,
                                      mainAxisSpacing: 6,
                                      crossAxisSpacing: 6,
                                      childAspectRatio: aspect,
                                    ),
                                itemCount: sorted.length,
                                itemBuilder: (context, i) => _ItemCard(
                                  item: sorted[i],
                                  onEdit: () => _openEditor(context, sorted[i]),
                                  onQuickActions: () =>
                                      _openQuickActions(context, sorted[i]),
                                ),
                              ),
                              if (showAzStrip)
                                Positioned(
                                  right: 2,
                                  top: 0,
                                  bottom: 90,
                                  child: Center(
                                    child: AlphabetStrip(
                                      letters: offsets.keys.toList(),
                                      onLetter: (l) {
                                        final target =
                                            AlphabetStrip.gridScrollOffsetFor(
                                              itemIndex: offsets[l]!,
                                              availableWidth: cons.maxWidth,
                                              horizontalPadding: 44,
                                              maxCrossAxisExtent: 145,
                                              crossAxisSpacing: 6,
                                              mainAxisSpacing: 6,
                                              childAspectRatio: aspect,
                                              leadingVerticalInset: 4,
                                            );
                                        _scroll.animateTo(
                                          target.clamp(
                                            0.0,
                                            _scroll.position.maxScrollExtent,
                                          ),
                                          duration: const Duration(
                                            milliseconds: 250,
                                          ),
                                          curve: Curves.easeInOut,
                                        );
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _emptyState(InventoryProvider inv) {
    if (inv.isLoading) {
      return const LoadingState(label: 'Loading shelf…');
    }
    if (inv.query.isNotEmpty) {
      return EmptyState(
        icon: Icons.search_off,
        message: 'No items match "${inv.query}".',
        actionLabel: 'Clear search',
        actionIcon: Icons.clear,
        onAction: () {
          _searchController.clear();
          inv.setQuery('');
        },
      );
    }
    return EmptyState(
      icon: Icons.inventory_2_outlined,
      message: inv.filter == StockFilter.all
          ? 'Your shelf is empty.\nTap + to add items you sell.'
          : 'No items match this filter.',
      actionLabel: inv.filter == StockFilter.all ? 'Add item' : 'Clear filter',
      actionIcon: inv.filter == StockFilter.all
          ? Icons.add
          : Icons.filter_alt_off,
      onAction: () {
        if (inv.filter != StockFilter.all) {
          inv.setFilter(StockFilter.all);
          return;
        }
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => const AddItemSheet(),
        );
      },
    );
  }

  void _openQuickActions(BuildContext context, Item item) {
    final inv = context.read<InventoryProvider>();
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                item.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            for (final status in [
              StockStatus.wellStocked,
              StockStatus.runningLow,
              StockStatus.outOfStock,
            ])
              ListTile(
                leading: Icon(
                  Icons.circle,
                  size: 12,
                  color: status.colors(AppColors.of(ctx)).foreground,
                ),
                title: Text(status.label),
                trailing: item.stockStatus == status
                    ? Icon(
                        Icons.check,
                        size: 18,
                        color: Theme.of(ctx).colorScheme.primary,
                      )
                    : null,
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final snapshot = await inv.statusSnapshot([item.id!]);
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                  final ok = await inv.setStockStatus(item.id!, status);
                  if (!context.mounted) return;
                  if (ok) {
                    HapticFeedback.selectionClick();
                    showAutoDismissSnackBar(
                      messenger,
                      message: '${item.name} → ${status.label}',
                      icon: Icons.check_circle,
                      action: SnackBarAction(
                        label: 'Undo',
                        onPressed: () async {
                          messenger.clearSnackBars();
                          await inv.restoreItemStatuses(snapshot);
                        },
                      ),
                    );
                  } else {
                    showAutoDismissSnackBar(
                      messenger,
                      message:
                          'Could not update ${item.name}. Please try again.',
                    );
                  }
                },
              ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                Icons.restore,
                size: 20,
                color: Theme.of(ctx).colorScheme.primary,
              ),
              title: const Text('Restocked - back to Well Stocked'),
              subtitle: const Text('Marks bought and stamps the date'),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                final snapshot = await inv.statusSnapshot([item.id!]);
                if (!context.mounted) return;
                Navigator.of(context).pop();
                final ok = await inv.restock([item.id!]);
                if (!context.mounted) return;
                if (ok) {
                  HapticFeedback.selectionClick();
                  showAutoDismissSnackBar(
                    messenger,
                    message: '${item.name} restocked',
                    icon: Icons.check_circle,
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () async {
                        messenger.clearSnackBars();
                        await inv.restoreItemStatuses(snapshot);
                      },
                    ),
                  );
                } else {
                  showAutoDismissSnackBar(
                    messenger,
                    message:
                        'Could not restock ${item.name}. Please try again.',
                  );
                }
              },
            ),
            ListTile(
              leading: Icon(
                Icons.archive_outlined,
                size: 20,
                color: StockStatus.cold.colors(AppColors.of(ctx)).foreground,
              ),
              title: Text(StockStatus.cold.label),
              subtitle: const Text(
                'Hidden from Shopping — for discontinued items',
              ),
              trailing: item.stockStatus == StockStatus.cold
                  ? const Icon(Icons.check, size: 18, color: Colors.teal)
                  : null,
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: ctx,
                  builder: (dialogCtx) => AlertDialog(
                    title: const Text('Archive this item?'),
                    content: Text(
                      '"${item.name}" will be hidden from Shopping. '
                      'Its past receipts stay unchanged.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogCtx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialogCtx, true),
                        child: const Text('Archive'),
                      ),
                    ],
                  ),
                );
                if (confirmed != true) return;
                if (!context.mounted) return;
                final messenger = ScaffoldMessenger.of(context);
                final snapshot = await inv.statusSnapshot([item.id!]);
                if (ctx.mounted) Navigator.pop(ctx);
                final ok = await inv.setStockStatus(item.id!, StockStatus.cold);
                if (!context.mounted) return;
                if (ok) {
                  showAutoDismissSnackBar(
                    messenger,
                    message: '${item.name} archived',
                    icon: Icons.archive_outlined,
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () async {
                        messenger.clearSnackBars();
                        await inv.restoreItemStatuses(snapshot);
                      },
                    ),
                  );
                } else {
                  showAutoDismissSnackBar(
                    messenger,
                    message:
                        'Could not archive ${item.name}. Please try again.',
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.remove_shopping_cart_outlined,
                size: 20,
                color: Colors.orange,
              ),
              title: const Text('Log loss / spoilage'),
              subtitle: const Text('Records a loss and marks the item Out'),
              onTap: () {
                Navigator.pop(ctx);
                _logLoss(context, item);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined, size: 20),
              title: const Text('Edit details'),
              onTap: () {
                Navigator.pop(ctx);
                _openEditor(context, item);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _logLoss(BuildContext context, Item item) async {
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SpoilageSheet(item: item),
    );
    if (result == null) return;
    final minor = parseMajorToMinor(result['value'] ?? '') ?? 0;
    final noteText = (result['note'] ?? '').trim();
    if (!context.mounted) return;
    if (minor <= 0) {
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: 'Enter the estimated value',
      );
      return;
    }
    final inv = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final snapshot = await inv.statusSnapshot([item.id!]);
    final spoilageId = await inv.logSpoilage(
      item.id!,
      minor,
      noteText.isEmpty ? null : noteText,
    );
    if (!context.mounted) return;
    if (spoilageId == null) {
      showAutoDismissSnackBar(
        messenger,
        message: 'Could not log the loss. Please try again.',
      );
      return;
    }
    HapticFeedback.selectionClick();
    showAutoDismissSnackBar(
      messenger,
      message: 'Loss logged for ${item.name}',
      icon: Icons.check_circle,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          await inv.deleteSpoilage(spoilageId);
          await inv.restoreItemStatuses(snapshot);
        },
      ),
    );
  }

  void _openEditor(BuildContext context, Item item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ItemEditorSheet(item: item),
    );
  }
}

class _ItemCard extends StatelessWidget {
  final Item item;
  final VoidCallback onEdit;
  final VoidCallback onQuickActions;

  const _ItemCard({
    required this.item,
    required this.onEdit,
    required this.onQuickActions,
  });

  String _stampHint() {
    final iso = item.lastStatusUpdated ?? item.lastRestocked;
    if (iso == null) return '';
    try {
      final dt = DateTime.parse(iso);
      final days = DateTime.now().difference(dt).inDays;
      if (days <= 0) return '• today';
      if (days == 1) return '• 1d ago';
      return '• ${days}d ago';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final sc = item.stockStatus.colors(c);
    final statusColor = sc.foreground;
    final statusLabel = item.stockStatus.label;
    final showPrice = item.usageType != UsageType.ingredientOnly;
    final stamp = _stampHint();
    final bigText = MediaQuery.textScalerOf(context).scale(1) > 1.15;

    return Semantics(
      container: true,
      button: true,
      label:
          '${item.name}, $statusLabel${stamp.isEmpty ? '' : ' $stamp'}'
          '${showPrice ? ', ${formatCurrency(item.price)}' : ''}',
      onTapHint: 'Double-tap to cycle stock status',
      onLongPressHint: 'More actions for ${item.name}',
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: () async {
            HapticFeedback.selectionClick();
            final inv = context.read<InventoryProvider>();
            final messenger = ScaffoldMessenger.of(context);
            final snapshot = await inv.statusSnapshot([item.id!]);
            final applied = await inv.cycleStockStatus(item.id!);
            if (!context.mounted) return;
            if (applied == null) {
              // B-21: debounced/failed taps get no fake success.
              showAutoDismissSnackBar(
                messenger,
                message: 'Could not update ${item.name}. Please try again.',
              );
              return;
            }
            showAutoDismissSnackBar(
              messenger,
              message: '${item.name} → ${applied.label}',
              icon: Icons.check_circle,
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  messenger.clearSnackBars();
                  await inv.restoreItemStatuses(snapshot);
                },
              ),
            );
          },
          onLongPress: onQuickActions,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 5, color: statusColor.withValues(alpha: 0.55)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.name,
                              maxLines: bigText ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (item.usageType != UsageType.retailOnly)
                            Icon(
                              item.usageType.icon,
                              size: 14,
                              color: c.subtleText,
                            ),
                          // DB-04: visible twin for the long-press actions.
                          IconButton(
                            icon: const Icon(Icons.more_vert, size: 20),
                            tooltip: 'More actions for ${item.name}',
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            padding: EdgeInsets.zero,
                            onPressed: onQuickActions,
                          ),
                        ],
                      ),
                      if (showPrice) ...[
                        const SizedBox(height: 2),
                        Text(
                          formatCurrency(item.price),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ],
                      const Spacer(),
                      Row(
                        children: [
                          Icon(Icons.circle, size: 10, color: statusColor),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              stamp.isEmpty
                                  ? statusLabel
                                  : '$statusLabel $stamp',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: statusColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      // DA-19: per-card "Tap to cycle" hint removed (taught in
                      // onboarding; the ⋮ button is the visible affordance).
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemEditorSheet extends StatefulWidget {
  final Item item;

  const _ItemEditorSheet({required this.item});

  @override
  State<_ItemEditorSheet> createState() => _ItemEditorSheetState();
}

class _ItemEditorSheetState extends State<_ItemEditorSheet> {
  late UsageType _usageType = widget.item.usageType;
  late StockStatus _stockStatus = widget.item.stockStatus;
  late final TextEditingController _name = TextEditingController(
    text: widget.item.name,
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.item.notes ?? '',
  );
  late final TextEditingController _price = TextEditingController(
    text: formatMinorPlain(widget.item.price),
  );
  String? _nameError;
  String? _priceError;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final newName = _name.text.trim();
    if (newName.isEmpty) {
      setState(() => _nameError = 'Name cannot be empty');
      return;
    }
    // DA-23/DB-26: inline price validation (negative prices blocked too).
    final parsedPrice = parseMajorToMinor(_price.text.trim());
    if (_usageType != UsageType.ingredientOnly &&
        (parsedPrice == null || parsedPrice <= 0)) {
      setState(() => _priceError = 'Enter a selling price above ₱0');
      return;
    }
    setState(() {
      _saving = true;
      _nameError = null;
      _priceError = null;
    });
    // An empty or zero price is a real value (e.g. ingredients): persist 0
    // instead of passing null, which copyWith interprets as "keep old price".
    final price = parsedPrice;
    final statusChanged = _stockStatus != widget.item.stockStatus;
    final nowIso = statusChanged ? DateTime.now().toIso8601String() : null;
    final error = await context.read<InventoryProvider>().updateItem(
      widget.item.copyWith(
        name: newName,
        price: price ?? 0,
        usageType: _usageType,
        stockStatus: _stockStatus,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        clearNotes: _notes.text.trim().isEmpty,
        lastStatusUpdated: nowIso,
        lastRestocked:
            (_stockStatus == StockStatus.wellStocked && statusChanged)
            ? nowIso
            : null,
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      setState(() => _nameError = error);
      showAutoDismissSnackBar(ScaffoldMessenger.of(context), message: error);
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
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
              icon: Icons.edit_outlined,
              title: 'Edit Item',
              onClose: () => Navigator.pop(context),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Item name',
                border: const OutlineInputBorder(),
                isDense: true,
                errorText: _nameError,
                prefixIcon: const Icon(Icons.label_outline, size: 20),
              ),
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            const SizedBox(height: 4),
            Text(
              'Renaming only changes the shelf. Past receipts keep the old name for audit.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.of(context).subtleText,
              ),
            ),
            if (_usageType == UsageType.ingredientOnly) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  'Not sold directly - no selling price needed.',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.of(context).subtleText,
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(height: 12),
              TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Selling Price (₱)',
                  prefixText: '₱ ',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  errorText: _priceError,
                ),
                onChanged: (_) {
                  if (_priceError != null) {
                    setState(() => _priceError = null);
                  }
                },
              ),
            ],
            const SizedBox(height: 12),
            SegmentedButton<UsageType>(
              segments: const [
                ButtonSegment(
                  value: UsageType.retailOnly,
                  label: Text('Retail'),
                ),
                ButtonSegment(
                  value: UsageType.ingredientOnly,
                  label: Text('Ingredient'),
                ),
                ButtonSegment(value: UsageType.both, label: Text('Both')),
              ],
              selected: {_usageType},
              onSelectionChanged: (s) => setState(() => _usageType = s.first),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(
                  width: 92,
                  child: Text('Shelf:', style: TextStyle(fontSize: 13)),
                ),
                Expanded(
                  // DB-26: explicit choices instead of tap-to-cycle.
                  child: SegmentedButton<StockStatus>(
                    segments: [
                      for (final s in const [
                        StockStatus.wellStocked,
                        StockStatus.runningLow,
                        StockStatus.outOfStock,
                      ])
                        ButtonSegment(
                          value: s,
                          label: Text(s.label),
                          icon: Icon(
                            Icons.circle,
                            size: 10,
                            color: s.colors(AppColors.of(context)).foreground,
                          ),
                        ),
                    ],
                    selected: _stockStatus == StockStatus.cold
                        ? <StockStatus>{}
                        : {_stockStatus},
                    onSelectionChanged: (sel) =>
                        setState(() => _stockStatus = sel.first),
                    showSelectedIcon: false,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notes,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notes',
                hintText: '"Buy from Aling Nena, cheaper"',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving ? const ButtonSpinner() : const Text('Save'),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

/// Spoilage editor bottom sheet. D-R33: scroll-controlled, safe-area-aware,
/// and padded by the keyboard inset so the save button stays visible.
class _SpoilageSheet extends StatefulWidget {
  final Item item;
  const _SpoilageSheet({required this.item});

  @override
  State<_SpoilageSheet> createState() => _SpoilageSheetState();
}

class _SpoilageSheetState extends State<_SpoilageSheet> {
  late final TextEditingController _value = TextEditingController(
    text: widget.item.price > 0 ? formatMinorPlain(widget.item.price) : '',
  );
  late final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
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
            SheetHeader(
              icon: Icons.report_problem_outlined,
              title: 'Log loss: ${widget.item.name}',
              onClose: () => Navigator.pop(context),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _value,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Estimated value (₱)',
                prefixText: '₱ ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, {
                  'value': _value.text,
                  'note': _note.text,
                }),
                child: const Text('Log loss'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
