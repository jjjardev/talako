import 'package:flutter/foundation.dart';
import '../database/database_helper.dart';
import '../models/customer.dart';
import '../models/customer_summary.dart';
import '../utils/app_logger.dart';

class CustomersProvider extends ChangeNotifier {
  final DatabaseHelper _db = DatabaseHelper.instance;
  List<CustomerSummary> _summaries = [];
  List<Customer> _allCustomers = [];

  List<CustomerSummary> get summaries => _summaries;
  List<Customer> get customers => _allCustomers;

  Future<void> loadCustomers() async {
    try {
      final rows = await _db.getCustomersWithBalances();
      final overdueIds = await _db.getAllOverdueCustomerIds();

      final summaries = <CustomerSummary>[];
      final allCustomers = <Customer>[];

      for (final row in rows) {
        final id = row['id'] as int;
        final name = row['name'] as String;
        final customer = Customer(
          id: id,
          name: name,
          createdAt: row['created_at'] as String,
        );
        final balance = (row['balance'] as num).toInt();
        final overdue = overdueIds.contains(id);
        summaries.add(
          CustomerSummary(
            customer: customer,
            balance: balance,
            hasOverdue: overdue,
          ),
        );
      }

      allCustomers.addAll(summaries.map((s) => s.customer));

      _summaries = summaries;
      _allCustomers = allCustomers;
    } catch (e, s) {
      logError('load-customers', e, s);
      _summaries = [];
      _allCustomers = [];
    }
    notifyListeners();
  }

  Future<void> loadAllCustomers() async {
    try {
      _allCustomers = await _db.getAllCustomers();
    } catch (e, s) {
      logError('load-all-customers', e, s);
      _allCustomers = [];
    }
    notifyListeners();
  }

  // NOTE (B-28): the unused debounced setSearch API (zero UI callers, and
  // its load pair raced on _allCustomers) was removed. Screens filter
  // summaries client-side instead.

  /// Atomic get-or-create via the DB layer (A-14).
  Future<Customer?> getOrCreateCustomer(String name) async {
    try {
      return await _db.getOrCreateCustomer(name);
    } catch (e, s) {
      logError('get-or-create-customer', e, s);
      return null;
    }
  }
}
