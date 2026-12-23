import 'package:material_ui/material_ui.dart';

import 'database/database.dart';
import 'database/seed.dart';
import 'scenarios/benchmark_page.dart';
import 'scenarios/box_page.dart';
import 'scenarios/maintenance_page.dart';
import 'scenarios/query_page.dart';
import 'scenarios/relations_page.dart';
import 'scenarios/transactions_page.dart';
import 'scenarios/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = Database();
  await db.open();
  await db.seedIfNeeded();
  runApp(ExampleApp(db: db));
}

/// One usage scenario of data_x, opened from the home page.
enum Scenario(final String title, final String subtitle, final IconData icon) {
  relations(
    'Relations & includes',
    'Cars, passengers, countries: nested includes and back-references like Entity Framework',
    Icons.account_tree_outlined,
  ),
  queries(
    'Queries',
    'Index conditions in the engine, filters and sorting in Dart, paging and counts',
    Icons.manage_search,
  ),
  box(
    'Key-value box',
    'Settings as one object without a key, cached values under String keys, notes under int keys',
    Icons.inventory_2_outlined,
  ),
  transactions(
    'Transactions & watch',
    'Bank transfers that commit all or nothing, balances updated by watch streams',
    Icons.sync_alt,
  ),
  maintenance('Maintenance', 'File size, stats, checkpoint, integrity check and compaction', Icons.build_outlined),
  benchmark('Benchmark', 'Hive CE, data_x Box, data_x Table and ObjectBox on the same workloads', Icons.speed);

  Widget page(Database db) => switch (this) {
    .relations => RelationsPage(db: db),
    .queries => QueryPage(db: db),
    .box => BoxPage(db: db),
    .transactions => TransactionsPage(db: db),
    .maintenance => MaintenancePage(db: db),
    .benchmark => const BenchmarkPage(),
  };
}

class const ExampleApp({super.key, required final Database db}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // The box scenario's darkMode and fontScale settings style the whole app,
    // live. watchField rebuilds only when that field changes.
    return Live<bool?>(
      () => db.settings.watchField((s) => s.darkMode, fireImmediately: true),
      (context, dark) => MaterialApp(
        title: 'data_x examples',
        debugShowCheckedModeBanner: false,
        themeMode: dark == true ? .dark : .light,
        theme: ThemeData(colorSchemeSeed: Colors.indigo),
        darkTheme: ThemeData(colorSchemeSeed: Colors.indigo, brightness: .dark),
        builder: (context, child) => Live<double?>(
          () => db.settings.watchField((s) => s.fontScale, fireImmediately: true),
          (context, scale) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: .linear(scale ?? 1)),
            child: child!,
          ),
        ),
        home: HomePage(db: db),
      ),
    );
  }
}

class const HomePage({super.key, required final Database db}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('data_x examples'),
        actions: [
          IconButton(
            tooltip: 'Reset demo data',
            icon: const Icon(Icons.restart_alt),
            onPressed: () async {
              await db.resetDemoData();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Demo data restored')));
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const .fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            'A NoSQL database for Flutter with a Rust engine. Pick a scenario: each one shows the code it runs.',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          for (final s in Scenario.values) _ScenarioCard(s, db: db),
        ],
      ),
    );
  }
}

class const _ScenarioCard(final Scenario scenario, {required final Database db}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const .symmetric(vertical: 6),
      clipBehavior: .antiAlias,
      child: InkWell(
        key: ValueKey(scenario),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => scenario.page(db))),
        child: Padding(
          padding: const .all(16),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: scheme.primaryContainer,
                child: Icon(scenario.icon, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(scenario.title, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(scenario.subtitle, style: TextStyle(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
