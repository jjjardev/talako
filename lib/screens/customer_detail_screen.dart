import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/transactions_provider.dart';
import '../utils/app_colors.dart';
import '../utils/currency_format.dart';
import '../utils/date_format.dart';
import '../utils/pay_flow.dart';
import '../utils/snackbars.dart';
import 'edit_transaction_sheet.dart';
import '../widgets/empty_state.dart';
import '../widgets/loading_state.dart';
import '../widgets/status_pill.dart';

class CustomerDetailScreen extends StatefulWidget {
  final int customerId;
  final String customerName;

  const CustomerDetailScreen({
    super.key,
    required this.customerId,
    required this.customerName,
  });

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  List<ActiveTransaction> _transactions = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _payAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mark all ${widget.customerName} receipts paid?'),
        content: Text(
          '${_transactions.length} receipt(s), remaining '
          '${formatCurrency(_totalOutstanding)}.\n\n'
          'You can undo this from the snackbar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, all paid'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final result = await context
        .read<TransactionsProvider>()
        .markAllPaidForCustomer(widget.customerId);
    if (!mounted) return;
    await _load();
    if (!mounted || result == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<TransactionsProvider>();
    showAutoDismissSnackBar(
      messenger,
      message:
          '${result.settled} receipt(s) settled · ${formatCurrency(result.collected)} collected',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          // Re-read at Undo time: any receipt settled again or edited during
          // the snackbar window must not be silently overwritten.
          final states = await provider.getPaymentStates(
            result.snapshots.map((s) => s['id'] as int).toList(),
          );
          for (final snapshot in result.snapshots) {
            final id = snapshot['id'] as int;
            final current = states[id];
            if (current == null ||
                (current['paid_amount'] as num).toInt() !=
                    (current['total_amount'] as num).toInt()) {
              showAutoDismissSnackBar(
                messenger,
                message: 'Receipt changed — undo unavailable.',
              );
              return;
            }
          }
          final restored = await provider.restorePaymentSnapshots(
            result.snapshots,
          );
          if (!restored) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Undo failed. Please try again.',
            );
          } else if (mounted) {
            await _load();
          }
        },
      ),
    );
  }

  /// Shows the confirmation only. The caller performs the delete exactly once.
  Future<bool> _confirmDelete(ActiveTransaction t) async {
    HapticFeedback.mediumImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this receipt?'),
        content: Text(
          '${t.customerName}: ${t.items.map((i) => i.itemName).join(", ")} - '
          'remaining ${formatCurrency(t.remaining)} will be erased.'
          '${t.transcribedToBook ? '\n\nThis entry is marked as transcribed to your physical book. Deleting it will not remove it from the book.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// Deletes the receipt once (after confirmation) and offers a snapshot Undo.
  Future<void> _deleteReceipt(ActiveTransaction t) async {
    final provider = context.read<TransactionsProvider>();
    final snapshot = await provider.deleteTransactionWithSnapshot(t.id);
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (snapshot == null) {
      showAutoDismissSnackBar(
        messenger,
        message: 'Could not delete the receipt. Please try again.',
      );
      return;
    }
    showAutoDismissSnackBar(
      messenger,
      message: 'Receipt deleted',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          final restored = await provider.restoreSnapshotIfAbsent(snapshot);
          if (!restored) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Receipt changed — undo unavailable.',
            );
          } else if (mounted) {
            await _load();
          }
        },
      ),
    );
  }

  Future<void> _showTransactionActions(ActiveTransaction t) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!t.isPaid)
              ListTile(
                leading: Icon(
                  Icons.payments,
                  color: AppColors.of(ctx).paidSurface,
                ),
                title: Text('Mark fully paid ${formatCurrency(t.remaining)}'),
                onTap: () => Navigator.pop(ctx, 'payfull'),
              ),
            if (!t.isOwnerConsumption)
              ListTile(
                leading: Icon(
                  t.transcribedToBook
                      ? Icons.menu_book
                      : Icons.menu_book_outlined,
                  color: Colors.teal,
                ),
                title: Text(
                  t.transcribedToBook
                      ? 'Untranscribe'
                      : 'Mark transcribed to book',
                ),
                onTap: () => Navigator.pop(ctx, 'toggle'),
              ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit receipt'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    final provider = context.read<TransactionsProvider>();
    if (action == 'payfull') {
      final amount = t.remaining;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Mark ${t.customerName} fully paid?'),
          content: Text('Remaining ${formatCurrency(amount)} will be settled.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Yes, fully paid'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final paidBefore = await provider.getPaidAmount(t.id);
      final ok = await provider.processPayment(t.id, amount);
      await _load();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      if (!ok) {
        showAutoDismissSnackBar(
          messenger,
          message: 'Could not record payment. Please try again.',
        );
        return;
      }
      showAutoDismissSnackBar(
        messenger,
        message: '${t.customerName} fully paid · ${formatCurrency(amount)}',
        icon: Icons.check_circle,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            messenger.clearSnackBars();
            if (paidBefore == null) return;
            final reversed = await provider.reversePaymentIfUnchanged(
              t.id,
              amount,
              paidBefore + amount,
            );
            if (!reversed) {
              showAutoDismissSnackBar(
                messenger,
                message: 'Receipt changed — undo unavailable.',
              );
            } else if (mounted) {
              await _load();
            }
          },
        ),
      );
      return;
    }
    if (action == 'edit') {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => EditTransactionSheet(transaction: t),
      );
      await _load();
      return;
    }
    final wasTranscribed = t.transcribedToBook;
    final success = wasTranscribed
        ? await provider.unmarkTranscribed(t.id)
        : await provider.markTranscribed(t.id);
    final transcribedAtAfter = await provider.getTranscribedAt(t.id);
    await _load();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!success) {
      showAutoDismissSnackBar(
        messenger,
        message: 'Transcription could not be updated. Please try again.',
      );
      return;
    }
    showAutoDismissSnackBar(
      messenger,
      message: wasTranscribed
          ? 'Removed transcription mark'
          : 'Marked transcribed to book',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          final current = await provider.getTranscribedAt(t.id);
          final expected = wasTranscribed ? null : transcribedAtAfter;
          if (current != expected) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Receipt changed — undo unavailable.',
            );
            return;
          }
          final ok = wasTranscribed
              ? await provider.markTranscribed(t.id)
              : await provider.unmarkTranscribed(t.id);
          if (!ok) {
            showAutoDismissSnackBar(
              messenger,
              message: 'Undo failed. Please try again.',
            );
          } else if (mounted) {
            await _load();
          }
        },
      ),
    );
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final txns = await context
        .read<TransactionsProvider>()
        .fetchCustomerTransactions(widget.customerId);
    if (!mounted) {
      return;
    }
    setState(() {
      _transactions = txns;
      _loading = false;
    });
  }

  int get _totalOutstanding {
    var sum = 0;
    for (final t in _transactions) {
      sum += t.remaining;
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.customerName), centerTitle: true),
      body: _loading
          ? const LoadingState(label: 'Loading receipts…')
          : _transactions.isEmpty
          ? EmptyState(
              icon: Icons.check_circle_outline,
              message: '${widget.customerName} has no active debts',
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(
                  bottom: 80,
                  left: 12,
                  right: 12,
                  top: 8,
                ),
                children: [
                  // DA-01: theme surface, never a hardcoded near-white shade.
                  Card(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Total Outstanding',
                                style: TextStyle(
                                  fontSize: 16,
                                  color: AppColors.of(context).subtleText,
                                ),
                              ),
                              Text(
                                formatCurrency(_totalOutstanding),
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                          if (_totalOutstanding > 0) ...[
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.of(
                                  context,
                                ).paidSurface,
                                foregroundColor: AppColors.of(
                                  context,
                                ).paidForeground,
                                minimumSize: const Size.fromHeight(52),
                              ),
                              onPressed: _payAll,
                              icon: const Icon(Icons.payments, size: 18),
                              label: const Text('Mark all as paid'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  for (final t in _transactions)
                    // DB-03: swipe-right means Pay everywhere in this app;
                    // delete lives on endToStart with a text label.
                    Dismissible(
                      key: ValueKey(t.id),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        color: Colors.red,
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.delete, color: Colors.white),
                            SizedBox(height: 2),
                            Text(
                              'Delete',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      confirmDismiss: (_) => _confirmDelete(t),
                      onDismissed: (_) => _deleteReceipt(t),
                      child: _ReceiptTile(
                        t: t,
                        onChanged: _load,
                        onDelete: (receipt) async {
                          if (await _confirmDelete(receipt)) {
                            await _deleteReceipt(receipt);
                          }
                        },
                        onLongPress: () => _showTransactionActions(t),
                        onMore: () => _showTransactionActions(t),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _ReceiptTile extends StatelessWidget {
  final ActiveTransaction t;
  final VoidCallback onChanged;
  final Future<void> Function(ActiveTransaction) onDelete;
  final VoidCallback onLongPress;
  final VoidCallback? onMore;

  const _ReceiptTile({
    required this.t,
    required this.onChanged,
    required this.onDelete,
    required this.onLongPress,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final txnDate = DateTime.tryParse(t.date) ?? DateTime(1970);
    final daysAgo = calendarDaysAgoIso(t.date);
    final todayDay = dateOnly(DateTime.now());
    final cutoff14 = todayDay.subtract(const Duration(days: kOverdueDays));
    final cutoff7 = todayDay.subtract(const Duration(days: 7));
    final txnDay = dateOnly(txnDate);
    final c = AppColors.of(context);

    Color bgColor;
    Color textColor;
    String statusLabel;
    String daysLabel;
    final formattedDate = formatDate(t.date);
    if (txnDay.isBefore(cutoff14)) {
      bgColor = c.overdueSurface;
      textColor = c.overdueForeground;
      statusLabel = 'Overdue';
      daysLabel = '$daysAgo days ago - $formattedDate';
    } else if (txnDay.isBefore(cutoff7)) {
      bgColor = c.watchSurface;
      textColor = c.watchForeground;
      statusLabel = 'Watch';
      daysLabel = '$daysAgo days ago - $formattedDate';
    } else {
      bgColor = c.recentSurface;
      textColor = c.recentForeground;
      statusLabel = 'Recent';
      daysLabel = daysAgo == 0
          ? 'Today - $formattedDate'
          : '$daysAgo days ago - $formattedDate';
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: bgColor,
      child: InkWell(
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        if (t.transcribedToBook) ...[
                          const TranscribedMark(),
                          const SizedBox(width: 4),
                        ],
                        StatusPill(
                          label: statusLabel,
                          surface: bgColor,
                          foreground: textColor,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            daysLabel,
                            style: TextStyle(fontSize: 12, color: textColor),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onMore != null)
                    IconButton(
                      icon: const Icon(Icons.more_vert),
                      tooltip: 'More actions for ${t.customerName}',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: onMore,
                    ),
                  IconButton(
                    tooltip: 'Delete receipt',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    style: IconButton.styleFrom(
                      foregroundColor: Colors.red.shade400,
                    ),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await onDelete(t);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Table(
                columnWidths: const {
                  0: FlexColumnWidth(3),
                  1: FlexColumnWidth(2),
                  2: FlexColumnWidth(2),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  for (final item in t.items)
                    TableRow(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            item.itemName,
                            style: TextStyle(fontSize: 13, color: textColor),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '${item.quantity} x ${formatCurrency(item.price)}',
                            style: TextStyle(fontSize: 13, color: textColor),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            formatCurrency(item.subtotal),
                            style: TextStyle(
                              fontSize: 13,
                              color: textColor,
                              fontWeight: FontWeight.w500,
                            ),
                            textAlign: TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const Divider(height: 8),
              Row(
                children: [
                  Text(
                    'Paid: ${formatCurrency(t.paidAmount)} of ${formatCurrency(t.totalAmount)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    formatCurrency(t.remaining),
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label:
                        'Pay ${formatCurrency(t.remaining)} for ${t.customerName}',
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.payments, size: 18),
                        label: const Text(
                          'Pay',
                          style: TextStyle(fontSize: 14),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: c.paidSurface,
                          foregroundColor: c.paidForeground,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        onPressed: () =>
                            openPayFlow(context, t, onAfter: onChanged),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
