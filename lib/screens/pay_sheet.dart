import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../utils/app_colors.dart';
import '../utils/currency_format.dart';
import '../utils/money.dart';
import '../widgets/sheet_header.dart';

class PaySheet extends StatefulWidget {
  final int transactionId;
  final String customerName;
  final int remainingBalance;

  const PaySheet({
    super.key,
    required this.transactionId,
    required this.customerName,
    required this.remainingBalance,
  });

  @override
  State<PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<PaySheet> {
  String _input = '';

  int get _displayAmount => parseMajorToMinor(_input) ?? 0;

  int get _newRemaining {
    final paid = _displayAmount;
    return widget.remainingBalance - paid;
  }

  bool get _isValid =>
      _displayAmount > 0 && _displayAmount <= widget.remainingBalance;

  bool get _isFullPayment =>
      isFullPayment(_displayAmount, widget.remainingBalance);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetHeader(
              icon: Icons.payments,
              title: 'Pay - ${widget.customerName}',
              onClose: () => Navigator.pop(context),
            ),
            const SizedBox(height: 16),
            Card(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      'Remaining Balance',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.of(context).subtleText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatCurrency(widget.remainingBalance),
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Divider(),
                    Text(
                      'Payment Amount',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.of(context).subtleText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _input.isEmpty
                          ? '₱ 0.00'
                          : formatCurrency(_displayAmount),
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: _isValid
                            ? AppColors.of(context).successForeground
                            : AppColors.of(context).overdueForeground,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (_input.isNotEmpty && _isValid) ...[
                      const SizedBox(height: 4),
                      Text(
                        _isFullPayment
                            ? 'Fully paid'
                            : 'Remaining: ${formatCurrency(_newRemaining)}',
                        style: TextStyle(
                          fontSize: 14,
                          color: _isFullPayment
                              ? AppColors.of(context).successForeground
                              : AppColors.of(context).watchForeground,
                        ),
                      ),
                    ],
                    if (_input.isNotEmpty && !_isValid)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          _displayAmount > widget.remainingBalance
                              ? 'More than ${formatCurrency(widget.remainingBalance)} — tap Pay full'
                              : 'Enter an amount above ₱0.00',
                          style: TextStyle(
                            color: AppColors.of(context).overdueForeground,
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // DB-09: Pay-full and denomination shortcuts are visible from
            // the empty state — full payment never requires typing first.
            if (!_isFullPayment) ...[
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  icon: const Icon(Icons.done_all, size: 20),
                  label: Text(
                    'Pay full ${formatCurrency(widget.remainingBalance)}',
                    style: const TextStyle(fontSize: 17),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.of(context).paidSurface,
                    foregroundColor: AppColors.of(context).paidForeground,
                  ),
                  onPressed: () => setState(() {
                    _input = formatMinorPlain(widget.remainingBalance);
                  }),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final amt in const [2000, 5000, 10000, 20000]) ...[
                    Expanded(
                      child: ActionChip(
                        label: Text(formatCurrency(amt)),
                        onPressed: () => setState(() {
                          final capped = amt > widget.remainingBalance
                              ? widget.remainingBalance
                              : amt;
                          _input = formatMinorPlain(capped);
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 12),
            ],
            _buildNumpad(),
            const SizedBox(height: 12),
            // DB-10: Confirm pinned below the numpad (thumb zone).
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: _isValid ? _confirm : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.of(context).paidSurface,
                  foregroundColor: AppColors.of(context).paidForeground,
                  disabledBackgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                  disabledForegroundColor: AppColors.of(context).subtleText,
                ),
                child: Text(
                  _isFullPayment
                      ? 'Confirm Full Payment'
                      : 'Confirm Payment (${formatCurrency(_displayAmount)})',
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNumpad() {
    return Column(
      children: [
        Row(
          children: [
            _numpadButton('1'),
            _numpadButton('2'),
            _numpadButton('3'),
          ],
        ),
        Row(
          children: [
            _numpadButton('4'),
            _numpadButton('5'),
            _numpadButton('6'),
          ],
        ),
        Row(
          children: [
            _numpadButton('7'),
            _numpadButton('8'),
            _numpadButton('9'),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: OutlinedButton(
                  onPressed: () {
                    if (!_input.contains('.')) {
                      setState(() => _input += _input.isEmpty ? '0.' : '.');
                    }
                  },
                  style: _numpadStyle(),
                  child: const Text('.', style: TextStyle(fontSize: 24)),
                ),
              ),
            ),
            _numpadButton('0'),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: OutlinedButton(
                  onPressed: () {
                    setState(() {
                      if (_input.isNotEmpty) {
                        _input = _input.substring(0, _input.length - 1);
                      }
                    });
                  },
                  style: _numpadStyle(),
                  child: const Icon(Icons.backspace, size: 24),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _numpadButton(String digit) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: OutlinedButton(
          onPressed: () {
            setState(() {
              if (_input.length < 10) {
                if (_input.contains('.')) {
                  final decimal = _input.split('.');
                  if (decimal[1].length < 2) _input += digit;
                } else {
                  _input += digit;
                }
              }
            });
          },
          style: _numpadStyle(),
          child: Text(digit, style: const TextStyle(fontSize: 24)),
        ),
      ),
    );
  }

  ButtonStyle _numpadStyle() {
    return OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      side: BorderSide(color: Colors.grey.shade300),
    );
  }

  void _confirm() {
    HapticFeedback.mediumImpact();
    // The sheet only returns the amount. openPayFlow owns the write so it can
    // gate the success snackbar and Undo on the actual database result.
    Navigator.pop(
      context,
      _isFullPayment ? widget.remainingBalance : _displayAmount,
    );
  }
}
