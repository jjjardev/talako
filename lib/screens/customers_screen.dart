import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/customers_provider.dart';
import '../utils/app_colors.dart';
import '../utils/currency_format.dart';
import '../widgets/empty_state.dart';
import '../widgets/status_pill.dart';
import 'add_credit_sheet.dart';
import 'customer_detail_screen.dart';

/// Read-only customer directory. Reached from the Credit Book AppBar;
/// shows customers with outstanding balances, biggest balance first by
/// default (DB-21), with search and an A–Z option.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  bool _byBalance = true;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CustomersProvider>().loadCustomers();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Customers'), centerTitle: true),
      body: Consumer<CustomersProvider>(
        builder: (context, provider, _) {
          final all = provider.summaries;
          var rows = _query.isEmpty
              ? all.toList()
              : all
                    .where(
                      (s) => s.customer.name.toLowerCase().contains(
                        _query.toLowerCase(),
                      ),
                    )
                    .toList();
          rows.sort(
            _byBalance
                ? (a, b) => b.balance.compareTo(a.balance)
                : (a, b) => a.customer.name.toLowerCase().compareTo(
                    b.customer.name.toLowerCase(),
                  ),
          );
          final c = AppColors.of(context);
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search customers...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                          ),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('Largest balance'),
                        selected: _byBalance,
                        onSelected: (_) => setState(() => _byBalance = true),
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('A–Z name'),
                      selected: !_byBalance,
                      onSelected: (_) => setState(() => _byBalance = false),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? _query.isNotEmpty
                          ? EmptyState(
                              icon: Icons.search_off,
                              message: 'No customers match "$_query".',
                              actionLabel: 'Clear search',
                              actionIcon: Icons.clear,
                              onAction: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            )
                          : EmptyState(
                              icon: Icons.people_outline,
                              message:
                                  'No customers with outstanding debts. '
                                  'Fully-paid customers appear in Settled Debts.',
                              actionLabel: 'Record a credit',
                              actionIcon: Icons.add,
                              onAction: () => showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                useSafeArea: true,
                                builder: (_) => const AddCreditSheet(),
                              ),
                            )
                    : RefreshIndicator(
                        onRefresh: () => provider.loadCustomers(),
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(12),
                          itemCount: rows.length,
                          itemBuilder: (context, index) {
                            final summary = rows[index];
                            final customer = summary.customer;
                            return Card(
                              child: ListTile(
                                leading: CircleAvatar(
                                  child: Text(
                                    customer.name.isNotEmpty
                                        ? customer.name[0].toUpperCase()
                                        : '?',
                                  ),
                                ),
                                title: Text(customer.name),
                                subtitle: Text(
                                  'Balance ${formatCurrency(summary.balance)}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // DA-17: overdue is visible in the
                                    // directory, not just in subtitle words.
                                    if (summary.hasOverdue)
                                      StatusPill(
                                        label: 'Overdue',
                                        surface: c.overdueSurface,
                                        foreground: c.overdueForeground,
                                        bordered: false,
                                      ),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.chevron_right),
                                  ],
                                ),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CustomerDetailScreen(
                                      customerId: customer.id!,
                                      customerName: customer.name,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
