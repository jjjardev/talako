import 'package:flutter/material.dart';

import '../utils/app_colors.dart';

enum UsageType { retailOnly, ingredientOnly, both }

extension UsageTypeX on UsageType {
  String get dbValue => switch (this) {
    UsageType.retailOnly => 'retail_only',
    UsageType.ingredientOnly => 'ingredient_only',
    UsageType.both => 'both',
  };

  String get label => switch (this) {
    UsageType.retailOnly => 'Retail',
    UsageType.ingredientOnly => 'Ingredient',
    UsageType.both => 'Both',
  };

  IconData get icon => switch (this) {
    UsageType.retailOnly => Icons.storefront_outlined,
    UsageType.ingredientOnly => Icons.soup_kitchen_outlined,
    UsageType.both => Icons.restaurant_menu,
  };

  static UsageType fromDb(String? value) => UsageType.values.firstWhere(
    (t) => t.dbValue == value,
    orElse: () => UsageType.retailOnly,
  );
}

enum StockStatus { wellStocked, runningLow, outOfStock, cold }

extension StockStatusX on StockStatus {
  String get dbValue => switch (this) {
    StockStatus.wellStocked => 'well_stocked',
    StockStatus.runningLow => 'running_low',
    StockStatus.outOfStock => 'out_of_stock',
    StockStatus.cold => 'cold',
  };

  String get label => switch (this) {
    StockStatus.wellStocked => 'Well Stocked',
    StockStatus.runningLow => 'Running Low',
    StockStatus.outOfStock => 'Out of Stock',
    StockStatus.cold => 'Archived',
  };

  /// Brightness-aware semantic pair (DA-03). Reuses the proven AppColors
  /// pairs so shelf status text passes contrast in both themes.
  ({Color surface, Color foreground}) colors(AppColors c) => switch (this) {
    StockStatus.wellStocked => (
      surface: c.successSurface,
      foreground: c.successForeground,
    ),
    StockStatus.runningLow => (
      surface: c.watchSurface,
      foreground: c.watchForeground,
    ),
    StockStatus.outOfStock => (
      surface: c.overdueSurface,
      foreground: c.overdueForeground,
    ),
    StockStatus.cold => (surface: c.coldSurface, foreground: c.coldForeground),
  };

  /// Tap-cycle: Well → Low → Out → Well. Cold is Archive-only, not in tap loop.
  StockStatus next() => switch (this) {
    StockStatus.wellStocked => StockStatus.runningLow,
    StockStatus.runningLow => StockStatus.outOfStock,
    StockStatus.outOfStock => StockStatus.wellStocked,
    StockStatus.cold => StockStatus.wellStocked,
  };

  static StockStatus fromDb(String? value) => StockStatus.values.firstWhere(
    (s) => s.dbValue == value,
    orElse: () => StockStatus.wellStocked,
  );
}
