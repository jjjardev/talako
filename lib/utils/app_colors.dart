import 'package:flutter/material.dart';

/// Semantic colors that adapt to light and dark themes. Replaces ad-hoc
/// `Colors.*.shade50` literals, which produced near-white blocks with dark
/// text on the dark theme.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color overdueSurface;
  final Color overdueForeground;
  final Color watchSurface;
  final Color watchForeground;
  final Color recentSurface;
  final Color recentForeground;
  final Color warningSurface;
  final Color warningForeground;
  final Color successSurface;
  final Color successForeground;
  final Color subtleText;

  /// Shelf "Cold / archived" pair.
  final Color coldSurface;
  final Color coldForeground;

  /// Paid-money action pair (Pay buttons): surface is the button fill,
  /// foreground is its label/icon color. One pair everywhere (DA-04).
  final Color paidSurface;
  final Color paidForeground;

  const AppColors({
    required this.overdueSurface,
    required this.overdueForeground,
    required this.watchSurface,
    required this.watchForeground,
    required this.recentSurface,
    required this.recentForeground,
    required this.warningSurface,
    required this.warningForeground,
    required this.successSurface,
    required this.successForeground,
    required this.subtleText,
    required this.coldSurface,
    required this.coldForeground,
    required this.paidSurface,
    required this.paidForeground,
  });

  static const light = AppColors(
    overdueSurface: Color(0xFFFFEBEE),
    overdueForeground: Color(0xFFB71C1C),
    watchSurface: Color(0xFFFFF3E0),
    // #BF360C = 5.11:1 on watchSurface (DA-02); #E65100 was only 3.46:1.
    watchForeground: Color(0xFFBF360C),
    recentSurface: Color(0xFFF5F5F5),
    recentForeground: Color(0xFF37474F),
    warningSurface: Color(0xFFFFF8E1),
    warningForeground: Color(0xFFBF360C),
    successSurface: Color(0xFFE8F5E9),
    successForeground: Color(0xFF1B5E20),
    subtleText: Color(0xFF616161),
    coldSurface: Color(0xFFECEFF1),
    coldForeground: Color(0xFF37474F),
    paidSurface: Color(0xFF1B5E20),
    paidForeground: Color(0xFFFFFFFF),
  );

  static const dark = AppColors(
    overdueSurface: Color(0xFF3E1616),
    overdueForeground: Color(0xFFFF8A80),
    watchSurface: Color(0xFF3E2A12),
    watchForeground: Color(0xFFFFB74D),
    recentSurface: Color(0xFF242424),
    recentForeground: Color(0xFFE0E0E0),
    warningSurface: Color(0xFF3E2A12),
    warningForeground: Color(0xFFFFCC80),
    successSurface: Color(0xFF14341E),
    successForeground: Color(0xFFA5D6A7),
    subtleText: Color(0xFFBDBDBD),
    coldSurface: Color(0xFF263238),
    coldForeground: Color(0xFFB0BEC5),
    paidSurface: Color(0xFFA5D6A7),
    paidForeground: Color(0xFF14341E),
  );

  @override
  AppColors copyWith({
    Color? overdueSurface,
    Color? overdueForeground,
    Color? watchSurface,
    Color? watchForeground,
    Color? recentSurface,
    Color? recentForeground,
    Color? warningSurface,
    Color? warningForeground,
    Color? successSurface,
    Color? successForeground,
    Color? subtleText,
    Color? coldSurface,
    Color? coldForeground,
    Color? paidSurface,
    Color? paidForeground,
  }) {
    return AppColors(
      overdueSurface: overdueSurface ?? this.overdueSurface,
      overdueForeground: overdueForeground ?? this.overdueForeground,
      watchSurface: watchSurface ?? this.watchSurface,
      watchForeground: watchForeground ?? this.watchForeground,
      recentSurface: recentSurface ?? this.recentSurface,
      recentForeground: recentForeground ?? this.recentForeground,
      warningSurface: warningSurface ?? this.warningSurface,
      warningForeground: warningForeground ?? this.warningForeground,
      successSurface: successSurface ?? this.successSurface,
      successForeground: successForeground ?? this.successForeground,
      subtleText: subtleText ?? this.subtleText,
      coldSurface: coldSurface ?? this.coldSurface,
      coldForeground: coldForeground ?? this.coldForeground,
      paidSurface: paidSurface ?? this.paidSurface,
      paidForeground: paidForeground ?? this.paidForeground,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      overdueSurface: Color.lerp(overdueSurface, other.overdueSurface, t)!,
      overdueForeground: Color.lerp(
        overdueForeground,
        other.overdueForeground,
        t,
      )!,
      watchSurface: Color.lerp(watchSurface, other.watchSurface, t)!,
      watchForeground: Color.lerp(watchForeground, other.watchForeground, t)!,
      recentSurface: Color.lerp(recentSurface, other.recentSurface, t)!,
      recentForeground: Color.lerp(
        recentForeground,
        other.recentForeground,
        t,
      )!,
      warningSurface: Color.lerp(warningSurface, other.warningSurface, t)!,
      warningForeground: Color.lerp(
        warningForeground,
        other.warningForeground,
        t,
      )!,
      successSurface: Color.lerp(successSurface, other.successSurface, t)!,
      successForeground: Color.lerp(
        successForeground,
        other.successForeground,
        t,
      )!,
      subtleText: Color.lerp(subtleText, other.subtleText, t)!,
      coldSurface: Color.lerp(coldSurface, other.coldSurface, t)!,
      coldForeground: Color.lerp(coldForeground, other.coldForeground, t)!,
      paidSurface: Color.lerp(paidSurface, other.paidSurface, t)!,
      paidForeground: Color.lerp(paidForeground, other.paidForeground, t)!,
    );
  }

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? light;
}
