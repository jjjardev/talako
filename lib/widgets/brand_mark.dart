import 'package:flutter/material.dart';

/// Simple owned wordmark (DA-24): ₱ badge + TalaKo, used on onboarding and
/// the DB gate so the product has a visual identity beyond seed teal.
class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: primary,
            borderRadius: BorderRadius.circular(size * 0.28),
          ),
          alignment: Alignment.center,
          child: Text(
            '₱',
            style: TextStyle(
              fontSize: size * 0.55,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'TalaKo',
          style: TextStyle(
            fontSize: size * 0.85,
            fontWeight: FontWeight.bold,
            color: primary,
          ),
        ),
      ],
    );
  }
}
