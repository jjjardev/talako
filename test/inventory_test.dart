import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:talako/database/database_helper.dart';
import 'package:talako/models/customer.dart';
import 'package:talako/models/item.dart';
import 'package:talako/models/spoilage_entry.dart';
import 'package:talako/models/stock_enums.dart';
import 'package:talako/providers/inventory_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Isolate this suite's database from other test files running in parallel.
    DatabaseHelper.databaseName = 'talako_inventory_test.db';
    final dbPath = await getDatabasesPath();
    await databaseFactory.deleteDatabase(
      join(dbPath, 'talako_inventory_test.db'),
    );
  });

  group('schema v3 migration', () {
    test('v2 database upgrades cleanly and preserves rows', () async {
      final dbPath = await getDatabasesPath();
      final legacyPath = join(dbPath, DatabaseHelper.databaseName);

      // Simulate an old v2 install.
      final legacy = await databaseFactory.openDatabase(
        legacyPath,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, v) async {
            await db.execute('''
          CREATE TABLE items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT UNIQUE NOT NULL,
            price REAL NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
            await db.execute('''
          CREATE TABLE customers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT UNIQUE NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
            await db.execute('''
          CREATE TABLE transactions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            customer_id INTEGER NOT NULL,
            date TEXT NOT NULL,
            total_amount REAL NOT NULL,
            paid_amount REAL NOT NULL DEFAULT 0,
            status TEXT NOT NULL DEFAULT 'ACTIVE',
            FOREIGN KEY (customer_id) REFERENCES customers(id)
          )
        ''');
            await db.execute('''
          CREATE TABLE transaction_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            transaction_id INTEGER NOT NULL,
            item_name TEXT NOT NULL,
            quantity INTEGER NOT NULL DEFAULT 1,
            price REAL NOT NULL,
            subtotal REAL NOT NULL,
            FOREIGN KEY (transaction_id) REFERENCES transactions(id) ON DELETE CASCADE
          )
        ''');
          },
        ),
      );
      await legacy.insert('items', {
        'name': 'Legacy Coke',
        'price': 40.0,
        'created_at': '2026-01-01T00:00:00.000',
      });
      await legacy.close();

      // Opening through the helper must trigger v2 -> v3.
      final db = DatabaseHelper.instance;
      final migrated = await db.getItemByName('Legacy Coke');
      expect(migrated, isNotNull);
      expect(migrated!.stockStatus, StockStatus.wellStocked);
      expect(migrated.usageType, UsageType.retailOnly);
      expect(migrated.price, 4000);

      // New tables exist and are usable.
      final spoilageId = await db.insertSpoilage(
        SpoilageEntry(
          itemId: migrated.id!,
          estimatedValue: 10,
          date: DateTime.now().toIso8601String(),
        ),
      );
      expect(spoilageId, greaterThan(0));
    });
  });

  group('stock & freshness', () {
    test('cycling stock status persists', () async {
      final db = DatabaseHelper.instance;
      final item = await db.insertItem(Item(name: 'Cycle Chips', price: 20));
      await db.updateItemStockStatus(item, StockStatus.runningLow.dbValue);
      var loaded = (await db.getAllItems()).firstWhere(
        (i) => i.name == 'Cycle Chips',
      );
      expect(loaded.stockStatus, StockStatus.runningLow);
      expect(loaded.lastStatusUpdated, isNotNull);

      await db.updateItemStockStatus(item, StockStatus.outOfStock.dbValue);
      loaded = (await db.getAllItems()).firstWhere(
        (i) => i.name == 'Cycle Chips',
      );
      expect(loaded.stockStatus, StockStatus.outOfStock);
    });

    test('restock resets status and stamps time', () async {
      final db = DatabaseHelper.instance;
      final a = await db.insertItem(
        Item(
          name: 'Restock Eggs',
          price: 9,
          stockStatus: StockStatus.outOfStock,
          usageType: UsageType.both,
        ),
      );
      await db.markItemsRestocked([a]);
      final loaded = (await db.getAllItems()).firstWhere((i) => i.id == a);
      expect(loaded.stockStatus, StockStatus.wellStocked);
      expect(loaded.lastRestocked, isNotNull);
    });
  });

  group('dishes schema', () {
    test(
      'legacy dishes table remains usable but unused by app flows',
      () async {
        final db = DatabaseHelper.instance;
        // The v5-era table stays on disk (rollback safety) - nothing writes it.
        final tables = await (await db.database).rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='dishes'",
        );
        expect(tables, isNotEmpty);
      },
    );
  });

  group('shelf filtering & sorting', () {
    test('urgent sort orders out -> low -> rest by name', () async {
      final db = DatabaseHelper.instance;
      final inv = InventoryProvider();

      await db.insertItem(Item(name: 'Sort Well', price: 5));
      await db.insertItem(
        Item(name: 'Sort Out', price: 6, stockStatus: StockStatus.outOfStock),
      );
      await db.insertItem(
        Item(name: 'Sort Low', price: 7, stockStatus: StockStatus.runningLow),
      );

      inv.setSort(ShelfSort.urgent);
      await inv.loadInventory();
      final items = inv.filteredItems;
      expect(
        items.indexOf(items.firstWhere((i) => i.name == 'Sort Out')),
        lessThan(items.indexOf(items.firstWhere((i) => i.name == 'Sort Low'))),
      );
      expect(
        items.indexOf(items.firstWhere((i) => i.name == 'Sort Low')),
        lessThan(items.indexOf(items.firstWhere((i) => i.name == 'Sort Well'))),
      );

      // Alpha restores name order regardless of status.
      inv.setSort(ShelfSort.alpha);
      final alphaNames = inv.filteredItems.map((i) => i.name).toList();
      final sortedNames = [...alphaNames]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      expect(
        alphaNames.join('|'),
        sortedNames.join('|'),
        reason: 'alpha sort must order case-insensitively',
      );
    });

    test('filter and sort persist via prefs', () async {
      final inv = InventoryProvider();
      inv.setFilter(StockFilter.lowOrOut);
      inv.setSort(ShelfSort.urgent);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('shelf_filter'), StockFilter.lowOrOut.index);
      expect(prefs.getString('shelf_sort'), ShelfSort.urgent.name);
      // restore for later suites sharing the mock
      inv.setFilter(StockFilter.all);
    });
  });

  group('owner consumption isolation', () {
    test('flagged transactions never reach the credit book', () async {
      final db = DatabaseHelper.instance;
      final customerId = await db.insertCustomer(
        Customer(name: 'Consumption Cust'),
      );

      final normalTxn = await db.insertTransactionWithItems(customerId, [
        {
          'item_name': 'Normal Sale Item',
          'quantity': 1,
          'price': 3000,
          'subtotal': 3000,
        },
      ]);
      final ownerTxn = await db.insertTransactionWithItems(null, [
        {
          'item_name': 'Snack Stash',
          'quantity': 1,
          'price': 2500,
          'subtotal': 2500,
        },
      ], isOwnerConsumption: true);

      final bookRows = await db.getActiveTransactionsWithCustomer();
      expect(bookRows.any((r) => r['id'] == normalTxn), isTrue);
      expect(
        bookRows.any((r) => r['id'] == ownerTxn),
        isFalse,
        reason: 'owner consumption must be excluded everywhere',
      );
      expect(await db.getCustomerByName('Personal Use'), isNull);

      final log = await db.getOwnerConsumptionLog();
      final ownerRow = log.firstWhere((r) => r['id'] == ownerTxn);
      expect(ownerRow['item_names'], 'Snack Stash');
    });
  });

  group('sales intelligence', () {
    test('normalized name matching for badges', () async {
      final db = DatabaseHelper.instance;
      final customerId = await db.insertCustomer(Customer(name: 'Badge Cust'));
      await db.insertTransactionWithItems(customerId, [
        {
          'item_name': 'Chips, Spicy',
          'quantity': 2,
          'price': 20,
          'subtotal': 40.0,
        },
      ]);

      final since = DateTime.now()
          .subtract(const Duration(days: 7))
          .toIso8601String();
      final counts = await db.getItemSaleCountsSince(since);
      expect(
        counts['chips, spicy'],
        1,
        reason: 'case-insensitive trim match against denormalized names',
      );
    });

    test('spoilage totals respect date window', () async {
      final db = DatabaseHelper.instance;
      final itemId = await db.insertItem(
        Item(name: 'Spoil Tomatoes', price: 15),
      );
      await db.insertSpoilage(
        SpoilageEntry(
          itemId: itemId,
          estimatedValue: 45,
          note: 'brownout',
          date: DateTime.now().toIso8601String(),
        ),
      );
      await db.insertSpoilage(
        SpoilageEntry(
          itemId: itemId,
          estimatedValue: 999,
          date: '2020-01-01T00:00:00.000',
        ),
      );
      final monthStart = DateTime(
        DateTime.now().year,
        DateTime.now().month,
      ).toIso8601String();
      final total = await db.spoilageTotalSince(monthStart);
      expect(total, greaterThanOrEqualTo(45.0));
      expect(
        total,
        lessThan(999.0),
        reason: 'entries outside the monthly window must be excluded',
      );

      final log = await db.getSpoilageLog();
      final entry = log.firstWhere((e) => e.itemName == 'Spoil Tomatoes');
      expect(entry.note, 'brownout');
    });
  });

  group('InventoryProvider', () {
    test('badges, filters and palengke lists', () async {
      final db = DatabaseHelper.instance;
      final inv = InventoryProvider();

      final hotId = await db.insertItem(
        Item(
          name: 'Prov Hot Item',
          price: 10,
          createdAt: '2026-01-01T00:00:00.000',
        ),
      );
      final customerId = await db.insertCustomer(
        Customer(name: 'Prov Badge Cust'),
      );
      for (int i = 0; i < 6; i++) {
        await db.insertTransactionWithItems(customerId, [
          {
            'item_name': 'prov hot item',
            'quantity': 1,
            'price': 10,
            'subtotal': 10.0,
          },
        ]);
      }

      final lowId = await db.insertItem(
        Item(
          name: 'Prov Low Item',
          price: 8,
          stockStatus: StockStatus.runningLow,
        ),
      );

      await inv.loadInventory();

      inv.setFilter(StockFilter.lowOrOut);
      expect(inv.filteredItems.any((i) => i.id == lowId), isTrue);
      expect(
        inv.filteredItems.any((i) => i.id == hotId),
        isFalse,
        reason: 'well-stocked hot item stays out of Low/Out filter',
      );
      inv.setFilter(StockFilter.all);

      expect(inv.shoppingList.any((i) => i.id == lowId), isTrue);
    });

    test('cycle helpers persist through provider', () async {
      final db = DatabaseHelper.instance;
      final inv = InventoryProvider();
      final id = await db.insertItem(Item(name: 'Prov Cycle Me', price: 7));
      await inv.loadInventory();
      await inv.cycleStockStatus(id);
      final loaded = (await db.getAllItems()).firstWhere((i) => i.id == id);
      expect(
        loaded.stockStatus,
        StockStatus.runningLow,
        reason: 'one cycle moves well_stocked -> running_low',
      );
    });

    test('archiving keeps items and deleting clears spoilage links', () async {
      final db = DatabaseHelper.instance;
      final inv = InventoryProvider();
      final id = await db.insertItem(Item(name: 'Prov Archive Me', price: 900));
      await inv.loadInventory();
      await inv.setStockStatus(id, StockStatus.cold);
      var loaded = (await db.getAllItems()).firstWhere((i) => i.id == id);
      expect(loaded.stockStatus, StockStatus.cold);
      expect(inv.shoppingList.any((i) => i.id == id), isFalse);

      await db.insertSpoilage(
        SpoilageEntry(
          itemId: id,
          estimatedValue: 900,
          date: DateTime.now().toIso8601String(),
        ),
      );
      await db.deleteItem(id);
      expect((await db.getAllItems()).any((i) => i.id == id), isFalse);
      final log = await db.getSpoilageLog();
      expect(log.every((e) => e.itemId != id), isTrue);
    });

    test('monthly report aggregates windows', () async {
      final db = DatabaseHelper.instance;
      final inv = InventoryProvider();
      final cust = await db.insertCustomer(Customer(name: 'Report Cust'));
      await db.insertTransactionWithItems(cust, [
        {
          'item_name': 'Report Item A',
          'quantity': 1,
          'price': 100,
          'subtotal': 100.0,
        },
      ]);
      final report = await inv.monthlyReport(DateTime.now());
      expect((report['sales'] as int), greaterThanOrEqualTo(100));
      expect(report['top_items'], isNotEmpty);
    });
  });
}
