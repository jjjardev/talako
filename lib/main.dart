import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'database/database_helper.dart';
import 'providers/customers_provider.dart';
import 'providers/inventory_provider.dart';
import 'providers/transactions_provider.dart';
import 'providers/theme_provider.dart';
import 'screens/main_shell.dart';
import 'screens/onboarding_screen.dart';
import 'screens/recovery_screen.dart';
import 'utils/app_constants.dart';
import 'utils/app_theme.dart';
import 'widgets/brand_mark.dart';
import 'widgets/loading_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // B-23: startup prefs reads must never crash-loop launch on a corrupted
  // stored value — fall back to defaults (system theme, show onboarding).
  ThemeMode themeMode = ThemeMode.system;
  var showOnboarding = true;
  bool? initialGrouped;
  StockFilter? initialShelfFilter;
  ShelfSort? initialShelfSort;
  try {
    final prefs = await SharedPreferences.getInstance();
    themeMode = ThemeProvider.loadMode(prefs);
    final storedVersion = prefs.getInt('onboarding_version') ?? 0;
    showOnboarding = storedVersion < kOnboardingVersion;
    // B-07: preload UI prefs so provider constructors don't race the user.
    initialGrouped = prefs.getBool('credit_grouped');
    final f = prefs.getInt('shelf_filter');
    if (f != null && f >= 0 && f < StockFilter.values.length) {
      initialShelfFilter = StockFilter.values[f];
    }
    if (prefs.getString('shelf_sort') == 'urgent') {
      initialShelfSort = ShelfSort.urgent;
    }
  } catch (_) {
    // defaults above stand
  }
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
      child: TalaKoApp(showOnboarding: showOnboarding),
    ),
  );
}

class TalaKoApp extends StatelessWidget {
  final bool showOnboarding;

  const TalaKoApp({super.key, required this.showOnboarding});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) {
        return MaterialApp(
          title: 'TalaKo',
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

class DatabaseGate extends StatefulWidget {
  final bool showOnboarding;

  const DatabaseGate({super.key, required this.showOnboarding});

  @override
  State<DatabaseGate> createState() => DatabaseGateState();
}

class DatabaseGateState extends State<DatabaseGate> {
  late Future<void> _open;

  @override
  void initState() {
    super.initState();
    _open = DatabaseHelper.instance.database;
  }

  void _retry() {
    setState(() {
      _open = DatabaseHelper.instance.database;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _open,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Center(child: BrandMark()),
                SizedBox(height: 24),
                LoadingState(label: 'Opening your book…'),
              ],
            ),
          );
        }
        if (snapshot.hasError) {
          return RecoveryScreen(onRetry: _retry);
        }
        return widget.showOnboarding
            ? const OnboardingScreen()
            : const MainShell();
      },
    );
  }
}
