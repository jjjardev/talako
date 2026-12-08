import 'package:flutter/material.dart';
import '../database/database_helper.dart';
import '../utils/app_colors.dart';
import '../utils/app_logger.dart';
import '../utils/date_format.dart';
import '../widgets/empty_state.dart';
import '../widgets/loading_state.dart';

class SettledDebtsScreen extends StatefulWidget {
  const SettledDebtsScreen({super.key});

  @override
  State<SettledDebtsScreen> createState() => _SettledDebtsScreenState();
}

class _SettledDebtsScreenState extends State<SettledDebtsScreen> {
  final _db = DatabaseHelper.instance;
  List<Map<String, dynamic>> _settledCustomers = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // B-12: try/finally so a failed load never strands the spinner.
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _settledCustomers = await _db.getSettledCustomers();
    } catch (e, s) {
      logError('settled-debts', e, s);
      _error = 'Could not load settled debts. Please try again.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settled Debts'), centerTitle: true),
      body: _loading
          ? const LoadingState(label: 'Loading settled debts…')
          : _error != null
          ? EmptyState(
              icon: Icons.cloud_off_outlined,
              message: _error!,
              actionLabel: 'Try again',
              actionIcon: Icons.refresh,
              onAction: _load,
            )
          : _settledCustomers.isEmpty
          ? EmptyState(
              icon: Icons.check_circle_outline,
              message:
                  'Fully-paid customers appear here when their debts are settled.',
              actionLabel: 'Back',
              actionIcon: Icons.arrow_back,
              onAction: () => Navigator.pop(context),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _settledCustomers.length,
              itemBuilder: (context, index) {
                final item = _settledCustomers[index];
                return ListTile(
                  leading: Icon(
                    Icons.check_circle,
                    color: AppColors.of(context).successForeground,
                  ),
                  title: Text(item['name'] as String),
                  subtitle: Text(
                    'Last cleared: ${formatDateShort(item['last_cleared'] as String)}',
                  ),
                );
              },
            ),
    );
  }
}
