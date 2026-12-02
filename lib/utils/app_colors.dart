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
  final Color moneyColor;
  final Color warningSurface;
  final Color warningForeground;
  final Color successSurface;
  final Color successForeground;
  final Color subtleText;

  const AppColors({
    required this.overdueSurface,
    required this.overdueForeground,
    required this.watchSurface,
    required this.watchForeground,
    required this.recentSurface,
    required this.recentForeground,
    required this.moneyColor,
    required this.warningSurface,
    required this.warningForeground,
    required this.successSurface,
    required this.successForeground,
    required this.subtleText,
  });

  static const light = AppColors(
    overdueSurface: Color(0xFFFFEBEE),
    overdueForeground: Color(0xFFB71C1C),
    watchSurface: Color(0xFFFFF3E0),
    watchForeground: Color(0xFFE65100),
    recentSurface: Color(0xFFF5F5F5),
    recentForeground: Color(0xFF37474F),
    moneyColor: Color(0xFF263238),
    warningSurface: Color(0xFFFFF8E1),
    warningForeground: Color(0xFFE65100),
    successSurface: Color(0xFFE8F5E9),
    successForeground: Color(0xFF1B5E20),
    subtleText: Color(0xFF616161),
  );

  static const dark = AppColors(
    overdueSurface: Color(0xFF3E1616),
    overdueForeground: Color(0xFFFF8A80),
    watchSurface: Color(0xFF3E2A12),
    watchForeground: Color(0xFFFFB74D),
    recentSurface: Color(0xFF242424),
    recentForeground: Color(0xFFE0E0E0),
    moneyColor: Color(0xFFFAFAFA),
    warningSurface: Color(0xFF3E2A12),
    warningForeground: Color(0xFFFFCC80),
    successSurface: Color(0xFF14341E),
    successForeground: Color(0xFFA5D6A7),
    subtleText: Color(0xFFBDBDBD),
  );

  @override
  AppColors copyWith({
    Color? overdueSurface,
    Color? overdueForeground,
    Color? watchSurface,
    Color? watchForeground,
    Color? recentSurface,
    Color? recentForeground,
    Color? moneyColor,
    Color? warningSurface,
    Color? warningForeground,
    Color? successSurface,
    Color? successForeground,
    Color? subtleText,
  }) {
    return AppColors(
      overdueSurface: overdueSurface ?? this.overdueSurface,
      overdueForeground: overdueForeground ?? this.overdueForeground,
      watchSurface: watchSurface ?? this.watchSurface,
      watchForeground: watchForeground ?? this.watchForeground,
      recentSurface: recentSurface ?? this.recentSurface,
      recentForeground: recentForeground ?? this.recentForeground,
      moneyColor: moneyColor ?? this.moneyColor,
      warningSurface: warningSurface ?? this.warningSurface,
      warningForeground: warningForeground ?? this.warningForeground,
      successSurface: successSurface ?? this.successSurface,
      successForeground: successForeground ?? this.successForeground,
      subtleText: subtleText ?? this.subtleText,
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
      moneyColor: Color.lerp(moneyColor, other.moneyColor, t)!,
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
    );
  }

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? light;
}
