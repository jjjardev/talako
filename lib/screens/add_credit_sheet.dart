import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/database_helper.dart';
import '../models/item.dart';
import '../providers/customers_provider.dart';
import '../providers/inventory_provider.dart';
import '../providers/transactions_provider.dart';
import '../models/stock_enums.dart';
import '../utils/app_logger.dart';
import '../utils/currency_format.dart';
import '../utils/money.dart';
import '../utils/snackbars.dart';
import '../widgets/loading_state.dart';
import '../widgets/sheet_header.dart';

class AddCreditSheet extends StatefulWidget {
  const AddCreditSheet({super.key});

  @override
  State<AddCreditSheet> createState() => _AddCreditSheetState();
}

class _AddCreditSheetState extends State<AddCreditSheet> {
  final _db = DatabaseHelper.instance;
  final _customerController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();

  List<String> _customerSuggestions = [];
  List<String> _itemSuggestions = [];
  Map<String, Item> _itemsByLowerName = {};
  final List<_LineItem> _items = [];
  bool _saving = false;
  bool _cashSale = false;
  String? _customerError;

  static const _draftCustomerKey = 'draft_credit_customer';
  static const _draftCashKey = 'draft_credit_cash';
  static const _draftLinesKey = 'draft_credit_lines';

  bool get _isDirty =>
      _customerController.text.isNotEmpty ||
      _items.any((i) => i.itemName.isNotEmpty || i.price > 0 || i.quantity > 1);

  @override
  void initState() {
    super.initState();
    _items.add(_LineItem());
    _loadSuggestions();
    _restoreDraft();
  }

  Future<void> _loadSuggestions() async {
    // B-20: a suggestions failure must never become an unhandled async throw.
    try {
      final customers = await _db.getCustomersByRecent();
      final itemNames = await _db.getAllItemNames();
      final items = await _db.getAllItems(newestFirst: false);
      if (!mounted) return;
      setState(() {
        _customerSuggestions = customers.map((c) => c.name).toList();
        _itemSuggestions = itemNames;
        _itemsByLowerName = {for (final i in items) i.name.toLowerCase(): i};
      });
    } catch (e, s) {
      logError('add-credit-suggestions', e, s);
    }
  }

  /// DB-08: interruption-proof draft (counter life is interruptions).
  Future<void> _restoreDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final customer = prefs.getString(_draftCustomerKey) ?? '';
      final cash = prefs.getBool(_draftCashKey) ?? false;
      final linesRaw = prefs.getString(_draftLinesKey);
      if (!mounted) return;
      if (customer.isEmpty && !cash && linesRaw == null) return;
      setState(() {
        _cashSale = cash;
        _customerController.text = customer;
        if (linesRaw != null) {
          final decoded = jsonDecode(linesRaw) as List;
          if (decoded.isNotEmpty) {
            for (final item in _items) {
              item.dispose();
            }
            _items.clear();
            for (final raw in decoded) {
              final m = Map<String, dynamic>.from(raw as Map);
              _items.add(
                _LineItem(
                  initialName: m['name'] as String? ?? '',
                  initialQuantity: (m['qty'] as num?)?.toInt() ?? 1,
                  initialPrice: (m['price'] as num?)?.toInt() ?? 0,
                ),
              );
            }
          }
        }
      });
    } catch (e, s) {
      logError('add-credit-restore-draft', e, s);
    }
  }

  Future<void> _persistDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_draftCustomerKey, _customerController.text);
      await prefs.setBool(_draftCashKey, _cashSale);
      await prefs.setString(
        _draftLinesKey,
        jsonEncode([
          for (final i in _items)
            {'name': i.itemName, 'qty': i.quantity, 'price': i.price},
        ]),
      );
    } catch (_) {
      // Draft persistence is best-effort.
    }
  }

  Future<void> _clearDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftCustomerKey);
      await prefs.remove(_draftCashKey);
      await prefs.remove(_draftLinesKey);
    } catch (_) {}
  }

  Future<bool> _confirmDiscardAndClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this credit?'),
        content: const Text('The items you typed will be cleared.'),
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
    if (confirmed == true) await _clearDraft();
    return confirmed == true;
  }

  Future<void> _attemptClose() async {
    if (!_isDirty) {
      Navigator.pop(context);
      return;
    }
    if (await _confirmDiscardAndClear() && mounted) {
      Navigator.pop(context);
    }
  }

  /// Exact, case-insensitive match against catalog items.
  void _autofillPrice(_LineItem line, String rawName) {
    if (line.priceTouched) return;
    final key = rawName.trim().toLowerCase();
    if (key.isEmpty) return;
    final price = _itemsByLowerName[key]?.price;
    if (price == null || price <= 0) return;
    line.price = price;
    line.priceController.text = formatMinorPlain(price);
  }

  int get _total {
    var sum = 0;
    for (final item in _items) {
      sum += item.quantity * item.price;
    }
    return sum;
  }

  @override
  void dispose() {
    _customerController.dispose();
    _scrollController.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    // DB-07: field-level error (never a keyboard-hidden snackbar), and
    // scroll+focus to the offending field.
    if (!_cashSale && _customerController.text.trim().isEmpty) {
      setState(
        () => _customerError = 'Enter a customer name or mark it already paid',
      );
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    // DB-06: a named line at ₱0 silently corrupts the book total.
    final named = _items.where((i) => i.itemName.trim().isNotEmpty).toList();
    if (named.any((i) => i.price <= 0)) {
      final bad = named.firstWhere((i) => i.price <= 0);
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: 'Enter a price above ₱0 for "${bad.itemName.trim()}"',
      );
      setState(() {});
      return;
    }
    final validItems = named;
    if (validItems.isEmpty) {
      showAutoDismissSnackBar(
        ScaffoldMessenger.of(context),
        message: 'Add at least one item',
      );
      return;
    }

    setState(() => _saving = true);
    // Capture before any await (B-20): no BuildContext use across gaps.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final inv = context.read<InventoryProvider>();
    try {
      final provider = context.read<CustomersProvider>();
      int? customerId;
      if (!_cashSale) {
        // B-20: inside the try, so a failure cannot strand _saving.
        final customer = await provider.getOrCreateCustomer(
          _customerController.text.trim(),
        );
        if (!mounted) return;
        if (customer == null || customer.id == null) {
          showAutoDismissSnackBar(
            ScaffoldMessenger.of(context),
            message: 'Failed to create customer. Please try again.',
          );
          return;
        }
        customerId = customer.id;
      }

      final itemNames = validItems.map((i) => i.itemName.trim()).toList();
      final quantities = validItems.map((i) => i.quantity).toList();
      final prices = validItems.map((i) => i.price).toList();
      final total = _total;
      final itemCount = validItems.length;

      final txnProvider = context.read<TransactionsProvider>();
      final txnId = await txnProvider.addTransactionWithItemNames(
        customerId,
        itemNames,
        quantities,
        prices,
        isCashSale: _cashSale,
      );
      if (!mounted) return;
      await _clearDraft();
      final wasCash = _cashSale;
      navigator.pop();
      showAutoDismissSnackBar(
        messenger,
        message:
            '${wasCash ? 'Sale recorded' : 'Credit added'} · '
            '$itemCount item(s) · ${formatCurrency(total)}',
        icon: Icons.check_circle,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            messenger.clearSnackBars();
            // Cash sales start fully paid; credits start unpaid.
            final expectedPaid = wasCash ? total : 0;
            final removed = await txnProvider.deleteTransactionIfUnchanged(
              txnId,
              expectedPaid,
            );
            if (!removed) {
              showAutoDismissSnackBar(
                messenger,
                message: 'Receipt changed — undo unavailable.',
              );
            }
          },
        ),
      );
      await inv.loadInventory();
      await _promptOutOfStockRestock(inv, itemNames, messenger);
    } catch (e, s) {
      logError('add-credit', e, s);
      if (mounted) {
        showAutoDismissSnackBar(
          ScaffoldMessenger.of(context),
          message: 'Could not save. Please check the entries and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Non-blocking nudge: selling something that was marked Out of Stock
  /// means it is clearly back on the shelf. Uses only objects captured
  /// before the sheet was dismissed - never a BuildContext.
  Future<void> _promptOutOfStockRestock(
    InventoryProvider inv,
    List<String> soldNames,
    ScaffoldMessengerState messenger,
  ) async {
    try {
      if (inv.items.isEmpty) return; // inventory never scanned - stay silent
      final oos = inv.items
          .where(
            (i) =>
                i.stockStatus == StockStatus.outOfStock &&
                soldNames.any((s) => s.toLowerCase() == i.name.toLowerCase()),
          )
          .toList();
      final targets = oos.where((i) => i.id != null).toList();
      if (targets.isEmpty) return;
      final names = targets.map((i) => i.name).join(', ');
      // B-20/DB-29: all matched items, one snackbar, failures surfaced.
      showAutoDismissSnackBar(
        messenger,
        message:
            '$names ${targets.length == 1 ? 'was' : 'were'} marked Out of Stock',
        action: SnackBarAction(
          label: 'Back in stock',
          onPressed: () async {
            messenger.clearSnackBars();
            var failed = false;
            for (final target in targets) {
              final err = await inv.updateItem(
                target.copyWith(stockStatus: StockStatus.wellStocked),
              );
              if (err != null) failed = true;
            }
            if (failed) {
              showAutoDismissSnackBar(
                messenger,
                message: 'Could not update stock. Please try again.',
              );
            }
          },
        ),
      );
    } catch (e) {
      logError('oos-nudge', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscardAndClear()) {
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
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                icon: Icons.add_circle_outline,
                title: _cashSale ? 'New Sale' : 'New Credit',
                onClose: _attemptClose,
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Already paid'),
                subtitle: const Text(
                  'Cash sale - does not appear in the Credit Book',
                ),
                value: _cashSale,
                onChanged: (v) {
                  setState(() {
                    _cashSale = v;
                    // DB-07: a cash sale visibly discards any typed customer.
                    if (v) {
                      _customerController.clear();
                      _customerError = null;
                    }
                  });
                  _persistDraft();
                },
              ),
              const SizedBox(height: 8),
              Autocomplete<String>(
                textEditingController: _customerController,
                optionsBuilder: (textEditingValue) {
                  if (textEditingValue.text.isEmpty) return [];
                  return _customerSuggestions.where(
                    (s) => s.toLowerCase().contains(
                      textEditingValue.text.toLowerCase(),
                    ),
                  );
                },
                fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
                  return TextFormField(
                    controller: controller,
                    focusNode: focusNode,
                    enabled: !_cashSale,
                    decoration: InputDecoration(
                      labelText:
                          'Customer Name (${_cashSale ? 'optional' : 'required'})',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.person),
                      errorText: _customerError,
                    ),
                    onChanged: (v) {
                      if (_customerError != null) {
                        setState(() => _customerError = null);
                      }
                      _persistDraft();
                    },
                  );
                },
                onSelected: (v) {
                  _customerController.text = v;
                  setState(() => _customerError = null);
                  _persistDraft();
                  // DB-26: move on to the first item field.
                  FocusScope.of(context).nextFocus();
                },
              ),
              const SizedBox(height: 4),
              const Text(
                'Items',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Scrollbar(
                  controller: _scrollController,
                  child: ListView(
                    controller: _scrollController,
                    children: [
                      ..._items.map((item) => _buildItemRow(item)),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Add another item'),
                        onPressed: () {
                          final line = _LineItem();
                          setState(() => _items.add(line));
                          _persistDraft();
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (_scrollController.hasClients) {
                              _scrollController.animateTo(
                                _scrollController.position.maxScrollExtent,
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOut,
                              );
                            }
                            // DB-26: focus lands on the new line.
                            line.priceFocus.requestFocus();
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(),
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
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const ButtonSpinner()
                      : Text(
                          _cashSale ? 'Save Sale' : 'Save Credit',
                          style: const TextStyle(fontSize: 18),
                        ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItemRow(_LineItem item) {
    return Card(
      key: ValueKey(item.id),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Autocomplete<String>(
                    textEditingController: item.nameController,
                    optionsBuilder: (textEditingValue) {
                      if (textEditingValue.text.isEmpty) return [];
                      return _itemSuggestions.where(
                        (s) => s.toLowerCase().contains(
                          textEditingValue.text.toLowerCase(),
                        ),
                      );
                    },
                    fieldViewBuilder:
                        (context, controller, focusNode, onSubmitted) {
                          return TextFormField(
                            controller: controller,
                            focusNode: focusNode,
                            decoration: const InputDecoration(
                              labelText: 'Item',
                              border: OutlineInputBorder(),
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                            ),
                            onChanged: (v) {
                              item.itemName = v;
                              _autofillPrice(item, v);
                              setState(() {});
                              _persistDraft();
                            },
                          );
                        },
                    onSelected: (v) {
                      item.itemName = v;
                      item.nameController.text = v;
                      setState(() => _autofillPrice(item, v));
                      _persistDraft();
                      item.priceFocus.requestFocus();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 100,
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                        tooltip: 'Decrease quantity',
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: item.quantity > 1
                            ? () {
                                setState(() => item.quantity--);
                                _persistDraft();
                              }
                            : null,
                      ),
                      Text(
                        '${item.quantity}',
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
                        onPressed: () {
                          setState(() => item.quantity++);
                          _persistDraft();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: item.priceController,
                    focusNode: item.priceFocus,
                    decoration: InputDecoration(
                      labelText: 'Price (₱)',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      prefixText: '₱ ',
                      errorText: item.price < 0
                          ? 'Price cannot be negative'
                          : (item.itemName.trim().isNotEmpty &&
                                item.price <= 0 &&
                                item.priceController.text.isNotEmpty)
                          ? 'Enter a price above ₱0'
                          : null,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (v) {
                      // Manual edits win - autofill never overwrites these.
                      item.priceTouched = true;
                      item.price = parseMajorToMinor(v) ?? 0;
                      setState(() {});
                      _persistDraft();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 80,
                  child: Text(
                    formatCurrency(item.quantity * item.price),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
                if (_items.length > 1)
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline,
                      color: Colors.red,
                      size: 20,
                    ),
                    tooltip: 'Remove item',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    // B-20: dispose the removed line's controllers/leaks.
                    onPressed: () {
                      item.dispose();
                      setState(() => _items.remove(item));
                      _persistDraft();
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

class _LineItem {
  static int _nextId = 0;
  final int id = _nextId++;
  String itemName = '';
  int quantity = 1;
  int price = 0;

  /// True once the user types a price manually - autofill then backs off.
  bool priceTouched = false;
  final TextEditingController nameController;
  final TextEditingController priceController;
  final FocusNode priceFocus = FocusNode();

  _LineItem({
    String initialName = '',
    int initialQuantity = 1,
    int initialPrice = 0,
  }) : itemName = initialName,
       quantity = initialQuantity,
       price = initialPrice,
       nameController = TextEditingController(text: initialName),
       priceController = TextEditingController(
         text: initialPrice > 0 ? formatMinorPlain(initialPrice) : '',
       );

  void dispose() {
    nameController.dispose();
    priceController.dispose();
    priceFocus.dispose();
  }
}
