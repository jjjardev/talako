import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/transactions_provider.dart';
import '../utils/currency_format.dart';
import '../utils/date_format.dart';
import '../utils/pay_flow.dart';
import '../utils/snackbars.dart';
import 'edit_transaction_sheet.dart';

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
            'You can undo this from the snackbar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.green.shade700),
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
          await provider.restorePaymentSnapshots(result.snapshots);
          if (mounted) await _load();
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
            '${t.transcribedToBook ? '\n\nThis entry is marked as transcribed to your physical book. Deleting it will not remove it from the book.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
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
      showAutoDismissSnackBar(messenger,
          message: 'Could not delete the receipt. Please try again.');
      return;
    }
    showAutoDismissSnackBar(
      messenger,
      message: 'Receipt deleted',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          messenger.clearSnackBars();
          final restored = await provider.restoreTransactionSnapshot(snapshot);
          if (!restored) {
            showAutoDismissSnackBar(messenger,
                message: 'Undo failed. Please try again.');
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!t.isOwnerConsumption)
              ListTile(
                leading: Icon(t.transcribedToBook
                    ? Icons.menu_book
                    : Icons.menu_book_outlined,
                    color: Colors.teal),
                title: Text(t.transcribedToBook
                    ? 'Untranscribe'
                    : 'Mark transcribed to book'),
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
    if (action == 'edit') {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => EditTransactionSheet(transaction: t),
      );
      await _load();
      return;
    }
    final wasTranscribed = t.transcribedToBook;
    final success = wasTranscribed
        ? await provider.unmarkTranscribed(t.id)
        : await provider.markTranscribed(t.id);
    await _load();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!success) {
      showAutoDismissSnackBar(messenger,
          message: 'Transcription could not be updated. Please try again.');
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
          final current = await provider.isTranscribed(t.id);
          if (current == null || current != !wasTranscribed) {
            showAutoDismissSnackBar(messenger,
                message: 'Receipt changed — undo unavailable.');
            return;
          }
          final ok = wasTranscribed
              ? await provider.markTranscribed(t.id)
              : await provider.unmarkTranscribed(t.id);
          if (!ok) {
            showAutoDismissSnackBar(messenger,
                message: 'Undo failed. Please try again.');
          } else if (mounted) {
            await _load();
          }
        },
      ),
    );
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final txns = await context.read<TransactionsProvider>()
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
          ? const Center(child: CircularProgressIndicator())
          : _transactions.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.check_circle_outline, size: 64, color: Colors.green),
                      const SizedBox(height: 16),
                      Text('${widget.customerName} has no active debts',
                          style: const TextStyle(fontSize: 18, color: Colors.grey)),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 80, left: 8, right: 8, top: 8),
                    children: [
                      Card(
                        color: Colors.teal.shade50,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('Total Outstanding',
                                      style: TextStyle(
                                          fontSize: 16,
                                          color: Colors.grey.shade800)),
                                  Text(
                                    formatCurrency(_totalOutstanding),
                                    style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.teal.shade900),
                                  ),
                                ],
                              ),
                              if (_totalOutstanding > 0) ...[
                                const SizedBox(height: 10),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.green.shade700,
                                    foregroundColor: Colors.white,
                                    minimumSize:
                                        const Size.fromHeight(42),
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
                        Dismissible(
                          key: ValueKey(t.id),
                          direction: DismissDirection.startToEnd,
                          background: Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.only(left: 20),
                            color: Colors.red,
                            child: const Icon(Icons.delete, color: Colors.white),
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

  const _ReceiptTile({
    required this.t,
    required this.onChanged,
    required this.onDelete,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final txnDate = DateTime.parse(t.date);
    final daysAgo = DateTime.now().difference(txnDate).inDays;
    final cutoff14 = DateTime.now().subtract(const Duration(days: 14));
    final cutoff7 = DateTime.now().subtract(const Duration(days: 7));

    Color bgColor;
    Color textColor;
    String daysLabel;
    final formattedDate = formatDate(t.date);
    if (txnDate.isBefore(cutoff14)) {
      bgColor = Colors.red.shade50;
      textColor = Colors.red.shade800;
      daysLabel = '$daysAgo days ago - $formattedDate (Overdue!)';
    } else if (txnDate.isBefore(cutoff7)) {
      bgColor = Colors.orange.shade50;
      textColor = Colors.orange.shade800;
      daysLabel = '$daysAgo days ago - $formattedDate';
    } else {
      bgColor = Colors.grey.shade50;
      textColor = Colors.grey.shade800;
      daysLabel = daysAgo == 0 ? 'Today - $formattedDate' : '$daysAgo days ago - $formattedDate';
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
                        const Tooltip(
                          message: 'In physical book',
                          child:
                              Icon(Icons.menu_book, size: 16, color: Colors.teal),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(daysLabel,
                            style: TextStyle(
                                fontSize: 12,
                                color: textColor.withValues(alpha: 0.6))),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Delete receipt',
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  style: IconButton.styleFrom(
                      foregroundColor: Colors.red.shade400),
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
                        child: Text(item.itemName,
                          style: TextStyle(fontSize: 13, color: textColor)),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text('${item.quantity} x ${formatCurrency(item.price)}',
                          style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.7)),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(formatCurrency(item.subtotal),
                          style: TextStyle(fontSize: 13, color: textColor, fontWeight: FontWeight.w500),
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const Divider(height: 16),
            Row(
              children: [
                Text('Paid: ${formatCurrency(t.paidAmount)} of ${formatCurrency(t.totalAmount)}',
                  style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.7))),
                const Spacer(),
                Text(formatCurrency(t.remaining),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor)),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.payments, size: 18),
                    label: const Text('Pay', style: TextStyle(fontSize: 14)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: () => openPayFlow(context, t, onAfter: onChanged),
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
