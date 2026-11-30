import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/transactions_provider.dart';
import '../utils/money.dart';
import '../utils/snackbars.dart';
import '../utils/currency_format.dart';
import '../screens/pay_sheet.dart';

Future<void> openPayFlow(
  BuildContext context,
  ActiveTransaction t, {
  VoidCallback? onAfter,
}) async {
  final amount = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => PaySheet(
      transactionId: t.id,
      customerName: t.customerName,
      remainingBalance: t.remaining,
    ),
  );
  if (amount == null) return;
  if (!context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final provider = context.read<TransactionsProvider>();
  final paidBefore = await provider.getPaidAmount(t.id);
  final success = await provider.processPayment(t.id, amount);
  if (!success) {
    showAutoDismissSnackBar(
      messenger,
      message: 'Payment was not recorded. Please try again.',
    );
    onAfter?.call();
    return;
  }

  final isFull = isFullPayment(amount, t.remaining);
  showAutoDismissSnackBar(
    messenger,
    message: isFull
        ? 'Payment complete!'
        : 'Payment of ${formatCurrency(amount)} recorded',
    action: SnackBarAction(
      label: 'Undo',
      onPressed: () async {
        messenger.clearSnackBars();
        // Revalidate: never subtract from a receipt whose payment state changed
        // while the snackbar was visible.
        if (paidBefore == null) return;
        final current = await provider.getPaidAmount(t.id);
        if (current == null || current != paidBefore + amount) {
          showAutoDismissSnackBar(
            messenger,
            message: 'Receipt changed — undo unavailable.',
          );
          return;
        }
        final reversed = await provider.reversePayment(t.id, amount);
        if (!reversed) {
          showAutoDismissSnackBar(
            messenger,
            message: 'Undo failed. Please review the receipt.',
          );
        }
      },
    ),
  );
  onAfter?.call();
}
