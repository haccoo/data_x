import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../benchmark/engine.dart';
import '../benchmark/runner.dart';
import 'widgets.dart';

/// Runs the benchmark in the app and shows the table.
class const BenchmarkPage({super.key}) extends StatefulWidget {
  @override
  State<BenchmarkPage> createState() => _BenchmarkPageState();
}

class _BenchmarkPageState extends State<BenchmarkPage> {
  bool running = false;
  String status = '';
  List<BenchEngine> engines = [];
  List<BenchResult> results = [];

  Future<void> _run() async {
    final list = defaultEngines();
    setState(() {
      running = true;
      engines = list;
      results = [];
      status = 'Starting…';
    });
    final found = await runBenchmarks(
      engines: list,
      log: (line) => mounted ? setState(() => status = line.replaceAll('\t', '  ·  ')) : null,
    );
    if (!mounted) return;
    setState(() {
      results = found;
      running = false;
      status = 'Done';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cell = {for (final r in results) (r.metric, r.engine): r.value};
    return Scaffold(
      appBar: AppBar(title: const Text('Benchmark')),
      body: ListView(
        padding: const .fromLTRB(16, 8, 16, 32),
        children: [
          Explainer(
            'Hive CE, data_x Box, data_x Table and ObjectBox run the same workloads, each in fresh files. '
            'Times in ms, memory and sizes in MB; lower is better; the best value is highlighted.'
            '${kDebugMode ? '\n\nThis is a debug build: Dart runs unoptimized, so numbers are much slower. '
                      'Run in profile or release mode for real figures.' : ''}',
            icon: kDebugMode ? Icons.warning_amber : Icons.speed,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: running ? null : _run,
            icon: const Icon(Icons.play_arrow),
            label: Text(running ? 'Running…' : 'Run benchmark'),
          ),
          if (running) ...[const SizedBox(height: 12), const LinearProgressIndicator()],
          if (status.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(status, style: Theme.of(context).textTheme.bodySmall),
          ],
          if (results.isNotEmpty) ...[
            const SectionTitle('Fixed metrics'),
            for (final m in Metric.values.where((m) => !m.extra)) _MetricCard(m, engines: engines, cell: cell),
            const SectionTitle('More CRUD and queries'),
            for (final m in Metric.values.where((m) => m.extra)) _MetricCard(m, engines: engines, cell: cell),
          ],
        ],
      ),
    );
  }
}

/// One metric: a bar per engine, the lowest (best) value highlighted.
class const _MetricCard(
  final Metric metric, {
  required final List<BenchEngine> engines,
  required final Map<(Metric, String), double?> cell,
}) extends StatelessWidget {
  static String _format(double? v) => switch (v) {
    null => '—',
    >= 100 => v.toStringAsFixed(1),
    _ => v.toStringAsFixed(2),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final values = [for (final e in engines) cell[(metric, e.name)]];
    final present = values.whereType<double>();
    final best = present.isEmpty ? null : present.reduce((a, b) => a < b ? a : b);
    final worst = present.isEmpty ? 1.0 : present.reduce((a, b) => a > b ? a : b);
    return Card(
      margin: const .symmetric(vertical: 4),
      child: Padding(
        padding: const .fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Text('${metric.label} · ${metric.unit.label}', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            for (var i = 0; i < engines.length; i++)
              Padding(
                padding: const .symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(width: 96, child: Text(engines[i].name, style: const TextStyle(fontSize: 12))),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: .circular(4),
                        child: LinearProgressIndicator(
                          value: values[i] == null || worst == 0 ? 0 : values[i]! / worst,
                          minHeight: 10,
                          color: values[i] == best ? scheme.primary : scheme.outline,
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 64,
                      child: Text(
                        _format(values[i]),
                        textAlign: .end,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: values[i] == best ? .w700 : .w400,
                          color: values[i] == best ? scheme.primary : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
