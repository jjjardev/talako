import 'package:flutter/material.dart';

/// Shared bottom-sheet header (DA-15): 20px primary icon, titleLarge title,
/// optional 48dp close button. Every form sheet uses this; no header drift.
class SheetHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback? onClose;

  const SheetHeader({
    super.key,
    required this.icon,
    required this.title,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (onClose != null)
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onClose,
          ),
      ],
    );
  }
}
