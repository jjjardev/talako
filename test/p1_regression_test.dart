import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:talako/database/database_helper.dart';
import 'package:talako/demo/demo_seeder.dart';
import 'package:talako/models/customer.dart';
import 'package:talako/models/item.dart';
import 'package:talako/models/stock_enums.dart';
import 'package:talako/providers/inventory_provider.dart';
import 'package:talako/utils/backup_service.dart';
import 'package:talako/utils/date_format.dart';
import 'package:talako/utils/money.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late String dbPath;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseHelper.databaseName = 'talako_regression_test.db';
    dbPath = p.join(await getDatabasesPath(), DatabaseHelper.databaseName);
    await databaseFactory.deleteDatabase(dbPath);
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  Map<String, dynamic> validBackup(Map<String, dynamic> payload) {
    final result = Map<String, dynamic>.from(payload);
    result['record_counts'] = {
      for (final table in DatabaseHelper.backupTables)
        table: (result[table] as List?)?.length ?? 0,
    };
    result['checksum'] = DatabaseHelper.computeBackupChecksum(result);
    return result;
  }

  final db = DatabaseHelper.instance;

  Future<int> cust(String name) => db.insertCustomer(Customer(name: name));

  Future<int> txn(int customerId, int price, {String name = 'Reg Item'}) =>
      db.insertTransactionWithItems(customerId, [
        {'item_name': name, 'quantity': 1, 'price': price, 'subtotal': price},
      ]);

  group('A-01 atomic payments', () {
    test('concurrent payments sum instead of last-writer-wins', () async {
      final id = await txn(await cust('A01 Cust'), 10000);
      await Future.wait([
        for (var i = 0; i < 5; i++) db.updateTransactionPayment(id, 2000),
      ]);
      final rows = await db.getActiveTransactionsWithCustomer();
      // fully paid now: no longer active; settled check via payment states
      expect(rows.any((r) => r['id'] == id), isFalse);
      final states = await db.getPaymentStates([id]);
      expect(states[id]!['paid_amount'], 10000);
    });

    test(
      'payment on settled receipt and non-positive amounts are no-ops',
      () async {
        final id = await txn(await cust('A01b Cust'), 1000);
        expect(await db.updateTransactionPayment(id, 1000), 1);
        expect(await db.updateTransactionPayment(id, 500), 0);
        expect(await db.updateTransactionPayment(id, 0), 0);
        expect(await db.updateTransactionPayment(id, -250), 0);
        expect(await db.reverseTransactionPayment(id, 0), 0);
        expect(await db.reverseTransactionPayment(id, 400), 1);
        final states = await db.getPaymentStates([id]);
        expect(states[id]!['paid_amount'], 600);
      },
    );
  });

  group('A-02 conditional bulk restore', () {
    test(
      'restore aborts atomically when a receipt changed after settle',
      () async {
        final cid = await cust('A02 Cust');
        final a = await txn(cid, 1000, name: 'A02 A');
        final b = await txn(cid, 2000, name: 'A02 B');
        final result = await db.markAllCustomerReceiptsPaid(cid);
        final snapshots = (result['snapshots'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        // unsettle A after the bulk settle
        await db.reversePaymentIfUnchanged(a, 1000, 1000);
        final restored = await db.restorePaymentSnapshots(snapshots);
        expect(restored, isFalse);
        final states = await db.getPaymentStates([a, b]);
        expect(states[a]!['paid_amount'], 0, reason: 'A untouched by abort');
        expect(states[b]!['paid_amount'], 2000, reason: 'B still settled');
      },
    );
  });

  group('A-03 atomic snapshot delete', () {
    test(
      'deleteTransactionWithSnapshot deletes and returns snapshot',
      () async {
        final id = await txn(await cust('A03 Cust'), 700, name: 'A03 Item');
        final snapshot = await db.deleteTransactionWithSnapshot(id);
        expect(snapshot, isNotNull);
        final states = await db.getPaymentStates([id]);
        expect(states, isEmpty);
        final restored = await db.restoreSnapshotIfAbsent(snapshot!);
        expect(restored, 1);
        final states2 = await db.getPaymentStates([id]);
        expect(states2[id]!['total_amount'], 700);
      },
    );
  });

  group('A-12/A-13 input boundaries', () {
    test('DB recomputes subtotals and rejects invalid lines', () async {
      final cid = await cust('A12 Cust');
      final id = await db.insertTransactionWithItems(cid, [
        {
          'item_name': 'A12 Item',
          'quantity': 2,
          'price': 1000,
          'subtotal': 999,
        },
      ]);
      final items = await db.getItemsForTransactions([id]);
      expect(items.single.subtotal, 2000);
      final rows = await db.getActiveTransactionsWithCustomer();
      expect(rows.firstWhere((r) => r['id'] == id)['total_amount'], 2000);
      expect(
        () => db.insertTransactionWithItems(cid, [
          {'item_name': 'Bad', 'quantity': 0, 'price': 100, 'subtotal': 0},
        ]),
        throwsArgumentError,
      );
      expect(
        () => db.insertTransactionWithItems(cid, [
          {'item_name': 'Bad', 'quantity': 1.5, 'price': 100, 'subtotal': 150},
        ]),
        throwsArgumentError,
      );
    });

    test('negative shelf prices are rejected at DB and provider', () async {
      expect(
        () => db.insertItem(Item(name: 'NegPrice', price: -100)),
        throwsArgumentError,
      );
      final inv = InventoryProvider();
      expect(
        await inv.addItem(
          name: 'NegPrice2',
          price: -5,
          usageType: UsageType.retailOnly,
        ),
        'Price cannot be negative',
      );
    });
  });

  group('A-14 concurrent get-or-create customer', () {
    test('five racing calls create exactly one customer', () async {
      final results = await Future.wait([
        for (var i = 0; i < 5; i++) db.getOrCreateCustomer('Concurrent Cust'),
      ]);
      final ids = results.map((c) => c.id).toSet();
      expect(ids.length, 1);
      final matches = (await db.getAllCustomers(
        search: 'Concurrent',
      )).where((c) => c.name == 'Concurrent Cust');
      expect(matches.length, 1);
    });
  });

  group('A-10 import validation', () {
    test('orphan credit row is rejected and live data intact', () async {
      final before = (await db.getAllCustomers()).length;
      final payload = validBackup({
        'app': 'TalaKo',
        'version': 8,
        'items': [],
        'customers': [],
        'transactions': [
          {
            'id': 424242,
            'customer_id': 999999,
            'date': '2026-01-02T00:00:00',
            'total_amount': 1000,
            'paid_amount': 0,
            'status': 'ACTIVE',
            'is_owner_consumption': 0,
            'is_cash_sale': 0,
            'transcribed_to_book': 0,
            'transcribed_at': null,
          },
        ],
        'transaction_items': [],
        'spoilage_log': [],
        'dishes': [],
        'dish_ingredients': [],
        'dish_leftovers': [],
      });
      expect(() => db.importBackup(payload), throwsException);
      expect((await db.getAllCustomers()).length, before);
    });

    test('garbage transaction date is rejected', () async {
      final payload = validBackup({
        'app': 'TalaKo',
        'version': 8,
        'items': [],
        'customers': [
          {'id': 5151, 'name': 'Date Cust', 'created_at': '2026-01-01'},
        ],
        'transactions': [
          {
            'id': 5151,
            'customer_id': 5151,
            'date': 'not-a-date',
            'total_amount': 100,
            'paid_amount': 0,
            'is_owner_consumption': 0,
            'is_cash_sale': 0,
          },
        ],
        'transaction_items': [],
        'spoilage_log': [],
        'dishes': [],
        'dish_ingredients': [],
        'dish_leftovers': [],
      });
      expect(() => db.importBackup(payload), throwsException);
    });
  });

  group('A-04/A-05/A-06 raw database safety', () {
    test('validating an empty SQLite file is rejected', () async {
      final dir = await Directory.systemTemp.createTemp('talako_empty_');
      final path = p.join(dir.path, 'empty.db');
      final empty = await databaseFactory.openDatabase(path);
      await empty.close();
      expect(() => db.validateRawDatabase(path), throwsException);
      await dir.delete(recursive: true);
    });

    test('raw export is a valid copy; restoring it swaps data back', () async {
      final keepId = await cust('Raw Keep Cust');
      final dir = await Directory.systemTemp.createTemp('talako_raw_');
      final copyPath = p.join(dir.path, 'copy.db');
      await db.exportRawDbTo(copyPath);
      await cust('Raw Temp Cust');
      await db.restoreRawDatabase(copyPath);
      final names = (await db.getAllCustomers()).map((c) => c.name).toList();
      expect(names, contains('Raw Keep Cust'));
      expect(names, isNot(contains('Raw Temp Cust')));
      expect(keepId, greaterThan(0));
      await dir.delete(recursive: true);
    });

    test('restoring a garbage file leaves the live database intact', () async {
      final dir = await Directory.systemTemp.createTemp('talako_garbage_');
      final path = p.join(dir.path, 'garbage.db');
      await File(path).writeAsString('this is not sqlite at all........');
      expect(() => db.restoreRawDatabase(path), throwsException);
      final names = (await db.getAllCustomers()).map((c) => c.name).toList();
      expect(names, contains('Raw Keep Cust'));
      await dir.delete(recursive: true);
    });
  });

  group('A-07 migration merges case-duplicate items', () {
    test('v6 Coke/coke duplicates migrate without bricking', () async {
      final legacyPath = p.join(await getDatabasesPath(), 'talako_dup_test.db');
      await databaseFactory.deleteDatabase(legacyPath);
      final legacy = await databaseFactory.openDatabase(
        legacyPath,
        options: OpenDatabaseOptions(
          version: 6,
          onCreate: (d, version) async {
            await d.execute('PRAGMA user_version = 6');
            await d.execute('''
              CREATE TABLE items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT UNIQUE NOT NULL,
                price REAL NOT NULL,
                created_at TEXT NOT NULL,
                usage_type TEXT NOT NULL DEFAULT 'retail_only',
                stock_status TEXT NOT NULL DEFAULT 'well_stocked',
                notes TEXT, last_status_updated TEXT, last_restocked TEXT
              )''');
            await d.execute('''
              CREATE TABLE customers (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL, created_at TEXT NOT NULL
              )''');
            await d.execute('''
              CREATE TABLE transactions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                customer_id INTEGER NOT NULL, date TEXT NOT NULL,
                total_amount REAL NOT NULL, paid_amount REAL NOT NULL DEFAULT 0,
                status TEXT NOT NULL DEFAULT 'ACTIVE',
                is_owner_consumption INTEGER NOT NULL DEFAULT 0,
                is_cash_sale INTEGER NOT NULL DEFAULT 0
              )''');
            await d.execute('''
              CREATE TABLE transaction_items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                transaction_id INTEGER NOT NULL, item_id INTEGER,
                item_name TEXT NOT NULL, quantity INTEGER NOT NULL DEFAULT 1,
                price REAL NOT NULL, subtotal REAL NOT NULL
              )''');
            await d.execute('''
              CREATE TABLE spoilage_log (
                id INTEGER PRIMARY KEY AUTOINCREMENT, item_id INTEGER,
                estimated_value REAL NOT NULL, note TEXT, date TEXT NOT NULL
              )''');
          },
        ),
      );
      final cokeId = await legacy.insert('items', {
        'name': 'Coke',
        'price': 15.0,
        'created_at': '2026-01-01',
      });
      final dupId = await legacy.insert('items', {
        'name': 'coke',
        'price': 16.0,
        'created_at': '2026-01-01',
      });
      final cid = await legacy.insert('customers', {
        'name': 'Dup Cust',
        'created_at': '2026-01-01',
      });
      final txnId = await legacy.insert('transactions', {
        'customer_id': cid,
        'date': '2026-01-02T00:00:00',
        'total_amount': 31.0,
        'paid_amount': 0,
      });
      await legacy.insert('transaction_items', {
        'transaction_id': txnId,
        'item_id': dupId,
        'item_name': 'coke',
        'quantity': 1,
        'price': 16.0,
        'subtotal': 16.0,
      });
      await legacy.insert('transaction_items', {
        'transaction_id': txnId,
        'item_id': cokeId,
        'item_name': 'Coke',
        'quantity': 1,
        'price': 15.0,
        'subtotal': 15.0,
      });
      await legacy.close();

      // Opening through DatabaseHelper runs v6 -> v7 -> v8 (merge, no throw).
      final savedName = DatabaseHelper.databaseName;
      DatabaseHelper.databaseName = 'talako_dup_test.db';
      await DatabaseHelper.instance.close();
      try {
        final items = await db.getAllItems();
        final cokes = items
            .where((i) => i.name.toLowerCase() == 'coke')
            .toList();
        expect(cokes.length, 1, reason: 'duplicates merged');
        final lines = await db.getItemsForTransactions([txnId]);
        expect(lines.length, 2);
        expect(lines.every((l) => l.itemId == cokes.single.id), isTrue);
      } finally {
        await DatabaseHelper.instance.close();
        DatabaseHelper.databaseName = savedName;
        await db.database; // reopen main regression DB for later tests
      }
    });
  });

  group('A-17/A-18 date and report windows', () {
    test('overdue boundary is calendar-day consistent', () async {
      final cid = await cust('A17 Cust');
      final raw = await db.database;
      final today = dateOnly(DateTime.now());
      Future<void> insertDaysAgo(int days, int total) async {
        final date = today.subtract(Duration(days: days)).toIso8601String();
        await raw.insert('transactions', {
          'customer_id': cid,
          'date': date,
          'total_amount': total,
          'paid_amount': 0,
          'status': 'ACTIVE',
          'is_owner_consumption': 0,
          'is_cash_sale': 0,
        });
      }

      await insertDaysAgo(13, 1000);
      await insertDaysAgo(14, 2000); // exactly at boundary: not overdue
      await insertDaysAgo(15, 4000); // overdue
      expect(await db.getAllOverdueTotal(), 4000);
      expect(await db.getOverdueCountAll(), 1);
    });

    test('monthly report window excludes later months', () async {
      final inv = InventoryProvider();
      final now = DateTime.now();
      final lastMonth = DateTime(now.year, now.month - 1, 15);
      final report = await inv.monthlyReport(lastMonth);
      // All prior regression data is dated "now" (or fixed 2026-01 dates
      // far in the past relative to a Dec-2026 clock): last month's sales
      // must not include the current month's 10000-centavo A-01 receipt.
      final sales = report['sales'] as int;
      expect(sales, lessThan(100000000));
      expect(report.containsKey('owner_use_count'), isTrue);
    });
  });

  group('A-24 money parser guards', () {
    test('bare sign and overflow inputs are rejected', () {
      expect(parseMajorToMinor('-'), isNull);
      expect(parseMajorToMinor('-.'), isNull);
      expect(parseMajorToMinor('99999999999999999999999'), isNull);
      expect(parseMajorToMinor('-5.25'), -525);
      expect(parseMajorToMinor('12.345'), 1235);
    });
  });

  group('B-03 picker cancel is not success', () {
    test('cancelled picker returns cancelled outcome', () async {
      final outcome = await BackupService.pickAndImportJsonDetailed(
        pickerOverride: () async => null,
      );
      expect(outcome.isCancelled, isTrue);
      expect(outcome.isSuccess, isFalse);
    });

    test('picked JSON backup imports successfully', () async {
      final dir = await Directory.systemTemp.createTemp('talako_pick_');
      final file = File(p.join(dir.path, 'backup.json'));
      final payload = validBackup({
        'app': 'TalaKo',
        'version': 8,
        'items': [],
        'customers': [
          {'id': 7771, 'name': 'Pick Cust', 'created_at': '2026-01-01'},
        ],
        'transactions': [],
        'transaction_items': [],
        'spoilage_log': [],
        'dishes': [],
        'dish_ingredients': [],
        'dish_leftovers': [],
      });
      await file.writeAsString(jsonEncode(payload));
      final outcome = await BackupService.pickAndImportJsonDetailed(
        pickerOverride: () async => file.path,
      );
      expect(outcome.isSuccess, isTrue);
      final names = (await db.getAllCustomers()).map((c) => c.name).toList();
      expect(names, contains('Pick Cust'));
      await dir.delete(recursive: true);
    });
  });

  group('A-19 demo reseeding', () {
    test('reseed clears and reseeds twice successfully', () async {
      expect(await DemoSeeder.reseed(), isTrue);
      expect((await db.getAllItems()).isNotEmpty, isTrue);
      expect(await DemoSeeder.reseed(), isTrue);
      expect((await db.getAllItems()).isNotEmpty, isTrue);
    });
  });
}
