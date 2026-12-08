import 'package:flutter/material.dart';
import '../database/database_helper.dart';
import '../models/customer.dart';
import '../models/item.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/spoilage_entry.dart';
import '../models/stock_enums.dart';
import '../utils/app_logger.dart';

enum StockFilter { all, retail, ingredients, lowOrOut, cold }

/// Shelf ordering. Alpha works with the A-Z strip; urgent puts
/// out-of-stock first, then running low, then the rest.
enum ShelfSort { alpha, urgent }

class InventoryProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;

  List<Item> _items = [];
  StockFilter _filter = StockFilter.all;
  ShelfSort _sort = ShelfSort.alpha;
  bool _loading = false;
  String _query = '';
  bool _prefsTouched = false;
  int _loadSeq = 0;

  List<Item> get items => _items;

  StockFilter get filter => _filter;
  ShelfSort get sort => _sort;
  bool get isLoading => _loading;
  String get query => _query;

  InventoryProvider({StockFilter? initialFilter, ShelfSort? initialSort}) {
    if (initialFilter != null) _filter = initialFilter;
    if (initialSort != null) _sort = initialSort;
    // Restore last-used Shelf layout (fire-and-forget).
    SharedPreferences.getInstance()
        .then((p) {
          // B-07: never clobber a filter/sort the user already picked.
          if (_prefsTouched) return;
          final f = p.getInt('shelf_filter');
          final so = p.getString('shelf_sort');
          var changed = false;
          if (f != null &&
              f >= 0 &&
              f < StockFilter.values.length &&
              f != _filter.index) {
            _filter = StockFilter.values[f];
            changed = true;
          }
          if (so == 'urgent' && _sort != ShelfSort.urgent) {
            _sort = ShelfSort.urgent;
            changed = true;
          }
          if (changed) notifyListeners();
        })
        .catchError((_) {});
  }

  void setFilter(StockFilter f) {
    if (_filter == f) return;
    _prefsTouched = true;
    _filter = f;
    SharedPreferences.getInstance().then(
      (p) => p.setInt('shelf_filter', f.index),
    );
    notifyListeners();
  }

  void setSort(ShelfSort sort) {
    if (_sort == sort) return;
    _prefsTouched = true;
    _sort = sort;
    SharedPreferences.getInstance().then(
      (p) => p.setString('shelf_sort', sort.name),
    );
    notifyListeners();
  }

  bool isLowOrOut(Item i) =>
      i.stockStatus == StockStatus.runningLow ||
      i.stockStatus == StockStatus.outOfStock;

  int _statusRank(Item i) => switch (i.stockStatus) {
    StockStatus.outOfStock => 0,
    StockStatus.runningLow => 1,
    StockStatus.wellStocked => 2,
    StockStatus.cold => 3,
  };

  /// Shelf search text (DB-20): name-contains, applied over the filter.
  void setQuery(String q) {
    if (_query == q) return;
    _query = q;
    notifyListeners();
  }

  List<Item> get filteredItems {
    var list = switch (_filter) {
      StockFilter.all => _items,
      StockFilter.retail =>
        _items.where((i) => i.usageType != UsageType.ingredientOnly).toList(),
      StockFilter.ingredients => _items.where((i) => i.isIngredient).toList(),
      StockFilter.lowOrOut => _items.where(isLowOrOut).toList(),
      StockFilter.cold =>
        _items.where((i) => i.stockStatus == StockStatus.cold).toList(),
    };
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      list = list.where((i) => i.name.toLowerCase().contains(q)).toList();
    }
    return _applySort(list);
  }

  /// Urgent sort: out-of-stock first, then low; name breaks ties.
  List<Item> _applySort(List<Item> list) {
    // B-16: always copy — sorting must never mutate the canonical _items
    // list as a side effect of a build-time getter.
    final copy = List<Item>.of(list);
    if (_sort == ShelfSort.urgent) {
      copy.sort((a, b) {
        final r = _statusRank(a).compareTo(_statusRank(b));
        if (r != 0) return r;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    } else {
      copy.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return copy;
  }

  List<Item> get shoppingList {
    final lowOrOutList = _items.where(isLowOrOut).toList();
    int rank(Item i) => switch (i.stockStatus) {
      StockStatus.outOfStock => 0,
      StockStatus.runningLow => 1,
      _ => 2,
    };
    lowOrOutList.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return lowOrOutList;
  }

  Item? itemById(int id) {
    for (final i in _items) {
      if (i.id == id) return i;
    }
    return null;
  }

  Future<void> loadInventory() async {
    final seq = ++_loadSeq;
    _loading = true;
    notifyListeners();
    try {
      final items = await _db.getAllItems(newestFirst: false);
      if (seq != _loadSeq) return;
      _items = items;
    } catch (e, s) {
      if (seq == _loadSeq) logError('load-inventory', e, s);
    }
    if (seq == _loadSeq) {
      _loading = false;
      notifyListeners();
    }
  }

  // ─── Shelf actions ─────────────────────────────────────────────────

  final Map<int, DateTime> _lastCycle = {};

  /// Cycles status and returns the status actually applied, or null when
  /// the tap was debounced, the item vanished, or the write failed (B-21).
  /// Callers must only show success/Undo when this is non-null.
  Future<StockStatus?> cycleStockStatus(int itemId) async {
    final now = DateTime.now();
    final last = _lastCycle[itemId];
    if (last != null && now.difference(last).inMilliseconds < 350) return null;
    _lastCycle[itemId] = now;
    final item = itemById(itemId);
    if (item == null) return null;
    final next = item.stockStatus.next();
    try {
      final changed = await _db.updateItemStockStatus(item.id!, next.dbValue);
      if (changed == 0) return null;
      await loadInventory();
      return next;
    } catch (e, s) {
      logError('cycle-stock', e, s);
      return null;
    }
  }

  Future<String?> addItem({
    required String name,
    required int price,
    required UsageType usageType,
    StockStatus stockStatus = StockStatus.wellStocked,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Name cannot be empty';
    if (price < 0) return 'Price cannot be negative';
    try {
      if (await _db.isItemNameTaken(trimmed)) {
        return 'Item already exists';
      }
    } catch (e, s) {
      logError('check-name-taken', e, s);
    }
    try {
      await _db.insertItem(
        Item(
          name: trimmed,
          price: price,
          usageType: usageType,
          stockStatus: stockStatus,
        ),
      );
      await loadInventory();
      return null;
    } catch (e, s) {
      if (e.toString().contains('UNIQUE') || e.toString().contains('2067')) {
        return 'Item already exists';
      }
      // B-11/A-13: never mask a real DB failure as "already exists".
      logError('add-item', e, s);
      return 'Failed to add item. Please try again.';
    }
  }

  /// Returns `null` on success, or an error string to show in UI.
  Future<String?> updateItem(Item item) async {
    final trimmed = item.name.trim();
    if (trimmed.isEmpty) return 'Name cannot be empty';
    if (item.price < 0) return 'Price cannot be negative';
    try {
      if (await _db.isItemNameTaken(trimmed, excludeId: item.id)) {
        return 'Item already exists';
      }
    } catch (e, s) {
      logError('check-name-taken', e, s);
    }
    try {
      await _db.updateItem(item.copyWith(name: trimmed));
      await loadInventory();
      return null;
    } catch (e, s) {
      final msg = e.toString();
      if (msg.contains('UNIQUE') || msg.contains('2067')) {
        return 'Item already exists';
      }
      logError('update-item', e, s);
      return 'Failed to update item';
    }
  }

  /// Direct status set (Shelf long-press quick actions). Returns success
  /// so callers can gate confirmation/Undo UI on the actual write (B-05).
  Future<bool> setStockStatus(int itemId, StockStatus status) async {
    try {
      final changed = await _db.updateItemStockStatus(itemId, status.dbValue);
      if (changed == 0) return false;
      await loadInventory();
      return true;
    } catch (e, s) {
      logError('set-stock-status', e, s);
      return false;
    }
  }

  /// Shelf status capture/restore for Undo (DB-18/DB-19).
  Future<List<Map<String, dynamic>>> statusSnapshot(List<int> ids) =>
      _db.statusSnapshotOf(ids);

  Future<bool> restoreItemStatuses(List<Map<String, dynamic>> snapshot) async {
    try {
      await _db.restoreItemStatuses(snapshot);
      await loadInventory();
      return true;
    } catch (e, s) {
      logError('restore-item-statuses', e, s);
      return false;
    }
  }

  /// Recent-first customer list for Add Credit suggestions.
  Future<List<Customer>> recentCustomers() => _db.getCustomersByRecent();

  Future<bool> restock(List<int> itemIds) async {
    try {
      await _db.markItemsRestocked(itemIds);
      await loadInventory();
      return true;
    } catch (e, s) {
      logError('restock', e, s);
      return false;
    }
  }

  // ─── Spoilage ──────────────────────────────────────────────────────

  /// Logs spoilage atomically (A-16). Returns the new spoilage row id, or
  /// null on failure so callers gate their success message (B-05).
  Future<int?> logSpoilage(
    int itemId,
    int value,
    String? note, {
    bool markEmpty = true,
  }) async {
    try {
      final id = await _db.insertSpoilageWithStatus(
        SpoilageEntry(
          itemId: itemId,
          estimatedValue: value,
          note: note,
          date: DateTime.now().toIso8601String(),
        ),
        markEmpty: markEmpty,
      );
      await loadInventory();
      return id;
    } catch (e, s) {
      logError('log-spoilage', e, s);
      return null;
    }
  }

  Future<bool> deleteSpoilage(int id) async {
    try {
      await _db.deleteSpoilage(id);
      return true;
    } catch (e, s) {
      logError('delete-spoilage', e, s);
      return false;
    }
  }

  Future<List<SpoilageEntry>> spoilageLog({int limit = 100}) =>
      _db.getSpoilageLog(limit: limit);

  Future<int> spoilageTotalSince(DateTime since) =>
      _db.spoilageTotalSince(since.toIso8601String());

  // ─── Owner consumption ─────────────────────────────────────────────

  /// Records personal use as an owner-consumption transaction with no
  /// customer. It never appears in the Credit Book. Returns the new
  /// transaction id (for Undo), or null on failure.
  Future<int?> recordOwnerUse(List<Map<String, dynamic>> lines) async {
    try {
      return await _db.insertTransactionWithItems(
        null,
        lines,
        isOwnerConsumption: true,
      );
    } catch (e, s) {
      logError('owner-use', e, s);
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> ownerUseLog({int limit = 200}) =>
      _db.getOwnerConsumptionLog(limit: limit);

  /// Owner-use total for [start, end), computed in SQL (A-18).
  Future<int> ownerUseTotalBetween(DateTime start, DateTime end) =>
      _db.ownerUseTotalSince(start.toIso8601String(), end.toIso8601String());

  // ─── Reports ───────────────────────────────────────────────────────

  Future<Map<String, dynamic>> monthlyReport(DateTime month) async {
    final monthStart = DateTime(month.year, month.month).toIso8601String();
    // A-18: bounded [start, nextMonth) windows computed in SQL.
    final nextMonth = DateTime(month.year, month.month + 1).toIso8601String();
    try {
      final summary = await _db.getSalesSummarySince(
        monthStart,
        isoBefore: nextMonth,
      );
      final spoilage = await _db.spoilageTotalSince(
        monthStart,
        isoBefore: nextMonth,
      );
      final topItems = await _db.getTopItemsSince(
        monthStart,
        isoBefore: nextMonth,
      );
      final ownerCountMonth = await _db.countOwnerUseSince(
        monthStart,
        nextMonth,
      );
      final sales = summary['sales'] ?? 0;
      final ownerUse = summary['owner_use'] ?? 0;
      return {
        'sales': sales,
        'collected': summary['collected'] ?? 0,
        'cash_sales': summary['cash_sales'] ?? 0,
        'owner_use': ownerUse,
        'spoilage': spoilage,
        'net': sales - ownerUse - spoilage,
        'top_items': topItems,
        'owner_use_count': ownerCountMonth,
      };
    } catch (e, s) {
      logError('monthly-report', e, s);
      return {
        'sales': 0,
        'collected': 0,
        'cash_sales': 0,
        'owner_use': 0,
        'spoilage': 0,
        'net': 0,
        'top_items': const [],
        'owner_use_count': 0,
      };
    }
  }
}
