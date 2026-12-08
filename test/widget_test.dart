import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:talako/database/database_helper.dart';
import 'package:talako/models/customer.dart';
import 'package:talako/providers/transactions_provider.dart';
import 'package:talako/screens/collections_screen.dart';
import 'package:talako/screens/edit_transaction_sheet.dart';
import 'package:talako/utils/app_colors.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late TransactionsProvider provider;
  late TestTransactionsProvider uiProvider;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseHelper.databaseName = 'talako_widget_test.db';
    final dir = await getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, 'talako_widget_test.db'));
  });

  // sqflite_common_ffi platform calls must run outside the widget test body.
  setUp(() async {
    final db = DatabaseHelper.instance;
    final raw = await db.database;
    for (final table in const [
      'transaction_items',
      'transactions',
      'customers',
    ]) {
      await raw.delete(table);
    }
    final cid = await db.insertCustomer(Customer(name: 'Widget Customer'));
    await db.insertTransactionWithItems(cid, [
      {
        'item_name': 'Widget Item',
        'quantity': 1,
        'price': 1000,
        'subtotal': 1000,
      },
    ]);
    final bookId = await db.insertTransactionWithItems(cid, [
      {'item_name': 'Book Item', 'quantity': 1, 'price': 500, 'subtotal': 500},
    ]);
    await db.markTranscribed(bookId);
    provider = TransactionsProvider();
    await provider.loadActiveTransactions();
    // A-22: populate the transcribed list, then return to the Active filter.
    await provider.setFilter(CreditBookFilter.transcribed);
    await provider.setFilter(CreditBookFilter.active);
    uiProvider = TestTransactionsProvider(provider);
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  Widget wrap(Widget child) => MaterialApp(
    theme: ThemeData.light(
      useMaterial3: true,
    ).copyWith(extensions: const [AppColors.light]),
    home: ChangeNotifierProvider<TransactionsProvider>.value(
      value: uiProvider,
      child: child,
    ),
  );

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(wrap(child));
    await tester.pump(const Duration(milliseconds: 800));
  }

  testWidgets('credit book keeps search field reachable with no results', (
    tester,
  ) async {
    await pump(tester, const CollectionsScreen());
    expect(find.byKey(const Key('credit_search_field')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('credit_search_field')),
      'nobody matches this',
    );
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.textContaining('No results for'), findsOneWidget);
    expect(
      find.byKey(const Key('credit_search_field')),
      findsOneWidget,
      reason: 'search must stay reachable in the empty state',
    );

    await tester.tap(find.text('Clear search'));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byKey(const Key('credit_search_field')), findsOneWidget);
  });

  testWidgets('filter chips switch the credit book view', (tester) async {
    await pump(tester, const CollectionsScreen());
    expect(find.text('Active'), findsOneWidget);
    expect(find.textContaining('Transcribed'), findsWidgets);
    await tester.tap(find.text('All open'));
    await tester.pump(const Duration(milliseconds: 800));
    expect(uiProvider.filter, CreditBookFilter.allOpen);
  });

  testWidgets('edit sheet shows the exact W1 transcription warning', (
    tester,
  ) async {
    final transcribed = provider.transcribedTransactions.last;
    await pump(tester, EditTransactionSheet(transaction: transcribed));
    expect(
      find.text(
        'This entry is marked as transcribed to your physical book. '
        'Saving will clear that mark.',
      ),
      findsOneWidget,
    );
  });
}

/// Suppresses DB-backed reloads inside the widget test's fake-async zone;
/// all assertions use the data seeded in [setUp].
class TestTransactionsProvider extends TransactionsProvider {
  TestTransactionsProvider(this._source);

  final TransactionsProvider _source;

  @override
  List<ActiveTransaction> get activeTransactions => _source.activeTransactions;

  @override
  List<ActiveTransaction> get transcribedTransactions =>
      _source.transcribedTransactions;

  @override
  List<GroupedCustomer> get groupedCustomers => _source.groupedCustomers;

  @override
  int get transcribedCount => _source.transcribedCount;

  @override
  int get totalOutstandingAll => _source.totalOutstandingAll;

  @override
  int get totalOverdueAll => _source.totalOverdueAll;

  @override
  int get overdueCountAll => _source.overdueCountAll;

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  bool get isGrouped => _source.isGrouped;

  @override
  Future<void> loadActiveTransactions() async {
    notifyListeners();
  }

  @override
  Future<void> setFilter(CreditBookFilter value) async {
    // Filter chip state is observable without a DB reload in widget tests.
    _filterOverride = value;
    notifyListeners();
  }

  CreditBookFilter _filterOverride = CreditBookFilter.active;

  @override
  CreditBookFilter get filter => _filterOverride;
}
