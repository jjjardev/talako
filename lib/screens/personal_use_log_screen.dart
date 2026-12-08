import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/inventory_provider.dart';
import '../utils/app_colors.dart';
import '../utils/app_logger.dart';
import '../utils/currency_format.dart';
import '../utils/date_format.dart';
import '../widgets/empty_state.dart';
import '../widgets/loading_state.dart';

class PersonalUseLogScreen extends StatefulWidget {
  /// Opens the record sheet (DA-20: empty states always offer a next step).
  final Future<void> Function()? onRecord;

  const PersonalUseLogScreen({super.key, this.onRecord});

  @override
  State<PersonalUseLogScreen> createState() => _PersonalUseLogScreenState();
}

class _PersonalUseLogScreenState extends State<PersonalUseLogScreen> {
  List<Map<String, dynamic>> _log = [];
  bool _loading = true;
  int _monthTotal = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // B-12/A-18: errors surface with retry; the month total comes from SQL
  // over the bounded month window, not a fetched page.
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final inv = context.read<InventoryProvider>();
      final now = DateTime.now();
      final monthStart = DateTime(now.year, now.month);
      final nextMonth = DateTime(now.year, now.month + 1);
      final results = await Future.wait([
        inv.ownerUseLog(),
        inv.ownerUseTotalBetween(monthStart, nextMonth),
      ]);
      if (!mounted) return;
      setState(() {
        _log = results[0] as List<Map<String, dynamic>>;
        _monthTotal = results[1] as int;
      });
    } catch (e, s) {
      logError('personal-use-log', e, s);
      if (mounted) {
        setState(
          () =>
              _error = 'Could not load the personal use log. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Personal use log'), centerTitle: true),
      body: _loading
          ? const LoadingState(label: 'Loading personal use log…')
          : _error != null
          ? EmptyState(
              icon: Icons.cloud_off_outlined,
              message: _error!,
              actionLabel: 'Try again',
              actionIcon: Icons.refresh,
              onAction: _load,
            )
          : Column(
              children: [
                Card(
                  margin: const EdgeInsets.all(12),
                  color: AppColors.of(context).watchSurface,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Consumed this month',
                          style: TextStyle(
                            fontSize: 15,
                            color: AppColors.of(context).subtleText,
                          ),
                        ),
                        Text(
                          formatCurrency(_monthTotal),
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppColors.of(context).watchForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _log.isEmpty
                      ? EmptyState(
                          icon: Icons.takeout_dining_outlined,
                          message: 'Nothing recorded yet',
                          actionLabel: widget.onRecord == null
                              ? null
                              : 'Record personal use',
                          actionIcon: Icons.add,
                          onAction: widget.onRecord == null
                              ? null
                              : () async {
                                  await widget.onRecord!();
                                  if (mounted) await _load();
                                },
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                            itemCount: _log.length,
                            itemBuilder: (context, i) {
                              final row = _log[i];
                              final names =
                                  (row['item_names'] as String? ?? '');
                              return ListTile(
                                leading: Icon(
                                  Icons.takeout_dining_outlined,
                                  color: AppColors.of(context).watchForeground,
                                ),
                                title: Text(
                                  names.isEmpty
                                      ? 'Stock taken'
                                      : names.replaceAll(',', ', '),
                                ),
                                subtitle: Text(
                                  formatDate(row['date'] as String),
                                ),
                                trailing: Text(
                                  formatCurrency(
                                    (row['total_amount'] as num).toInt(),
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
    );
  }
}
