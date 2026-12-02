import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/customers_provider.dart';
import '../utils/currency_format.dart';
import 'customer_detail_screen.dart';

/// Read-only customer directory (spec §5 / D-R41 / D-R43). Reached from the
/// Credit Book AppBar; shows customers with outstanding balances, refreshes via
/// pull-to-refresh, and renders an explicit empty state.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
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
          final rows = provider.summaries.toList()
            ..sort(
              (a, b) => a.customer.name.toLowerCase().compareTo(
                b.customer.name.toLowerCase(),
              ),
            );
          if (rows.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.people_outline,
                    size: 64,
                    color: Colors.grey,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'No customers with outstanding debts',
                    style: TextStyle(fontSize: 18, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Back to Credit Book'),
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () => provider.loadCustomers(),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(8),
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
                      'Balance ${formatCurrency(summary.balance)}'
                      '${summary.hasOverdue ? ' · Overdue' : ''}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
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
          );
        },
      ),
    );
  }
}
