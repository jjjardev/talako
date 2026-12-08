import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'database/database_helper.dart';
import 'demo/demo_seeder.dart';
import 'main.dart' show DatabaseGate;
import 'providers/customers_provider.dart';
import 'providers/inventory_provider.dart';
import 'providers/transactions_provider.dart';
import 'providers/theme_provider.dart';
import 'utils/app_constants.dart';
import 'utils/app_theme.dart';

/// Demo entry — side-by-side install (`com.talako.app.demo`, `TalaKo Demo`).
/// Same codebase, separate DB (`talako_demo.db`), preset local data, no internet.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Isolate demo from prod: different file on disk, different prefs namespace
  // (prefs is per package, so com.talako.app.demo already isolates,
  // but we also keep DB name distinct for clarity when testing prod+demo together).
  DatabaseHelper.databaseName = 'talako_demo.db';

  final prefs = await SharedPreferences.getInstance();
  final themeMode = ThemeProvider.loadMode(prefs);
  final storedVersion = prefs.getInt('onboarding_version') ?? 0;
  final demoVersion = prefs.getInt('demo_version') ?? 0;
  final initialGrouped = prefs.getBool('credit_grouped');
  StockFilter? initialShelfFilter;
  final f = prefs.getInt('shelf_filter');
  if (f != null && f >= 0 && f < StockFilter.values.length) {
    initialShelfFilter = StockFilter.values[f];
  }
  final initialShelfSort = prefs.getString('shelf_sort') == 'urgent'
      ? ShelfSort.urgent
      : null;

  // Seed once per install (or after demo_version bump). B-15: only stamp
  // demo_version when seeding verified complete, so failures retry.
  if (demoVersion < DemoSeeder.demoVersion) {
    final ok = await DemoSeeder.seed();
    if (ok) {
      await prefs.setInt('demo_version', DemoSeeder.demoVersion);
      // Skip onboarding for instant demo showcase — comment next line to keep tutorial.
      await prefs.setInt('onboarding_version', 999);
    }
  }

  final showOnboarding =
      (prefs.getInt('onboarding_version') ?? storedVersion) <
      kOnboardingVersion;

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => ThemeProvider(initialMode: themeMode),
        ),
        ChangeNotifierProvider(create: (_) => CustomersProvider()),
        ChangeNotifierProvider(
          create: (_) => TransactionsProvider(initialGrouped: initialGrouped),
        ),
        ChangeNotifierProvider(
          create: (_) => InventoryProvider(
            initialFilter: initialShelfFilter,
            initialSort: initialShelfSort,
          ),
        ),
      ],
      child: TalaKoDemoApp(showOnboarding: showOnboarding),
    ),
  );
}

class TalaKoDemoApp extends StatelessWidget {
  final bool showOnboarding;

  const TalaKoDemoApp({super.key, required this.showOnboarding});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) {
        return MaterialApp(
          title: 'TalaKo Demo',
          debugShowCheckedModeBanner: false,
          themeMode: themeProvider.themeMode,
          theme: buildAppTheme(Brightness.light),
          darkTheme: buildAppTheme(Brightness.dark),
          home: DatabaseGate(showOnboarding: showOnboarding),
        );
      },
    );
  }
}
