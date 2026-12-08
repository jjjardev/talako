import 'package:flutter/material.dart';

/// One pill dialect for all status indicators (DA-13): tinted surface,
/// optional border, 12sp bold label. Paid pills pass borderless pairs;
/// age pills pass their AppColors surface/foreground.
class StatusPill extends StatelessWidget {
  final String label;
  final Color surface;
  final Color foreground;
  final bool bordered;

  const StatusPill({
    super.key,
    required this.label,
    required this.surface,
    required this.foreground,
    this.bordered = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(10),
        border: bordered
            ? Border.all(color: foreground.withValues(alpha: 0.4))
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
  }
}

/// Book-transcribed marker, pinned to one position everywhere (DA-13):
/// callers place it leading, before the name.
class TranscribedMark extends StatelessWidget {
  const TranscribedMark({super.key});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'In physical book',
      child: Icon(
        Icons.menu_book,
        size: 16,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
