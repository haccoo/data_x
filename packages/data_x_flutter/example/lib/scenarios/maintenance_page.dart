import 'dart:io';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database.dart';
import 'widgets.dart';

/// Maintenance: what the file holds, and how to keep it small and healthy.
class const MaintenancePage({super.key, required final Database db}) extends StatefulWidget {
  @override
  State<MaintenancePage> createState() => _MaintenancePageState();
}

class _MaintenancePageState extends State<MaintenancePage> {
  Database get db => widget.db;
  DataXMaintenance get maintenance => db.maintenance;

  late DataXStats stats = maintenance.stats();
  final log = <(String, String)>[];
  bool busy = false;

  int _size(String path) {
    final f = File(path);
    return f.existsSync() ? f.lengthSync() : 0;
  }

  int get fileBytes => _size(maintenance.path);
  int get walBytes => _size('${maintenance.path}-wal');

  /// Everything on disk: committed pages live in the WAL until a checkpoint copies them.
  int get diskBytes => fileBytes + walBytes;

  static String mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';

  /// Runs [action], logs its result and timing, refreshes the stats.
  Future<void> _run(String name, Future<String> Function() action) async {
    setState(() => busy = true);
    final sw = Stopwatch()..start();
    try {
      final result = await action();
      sw.stop();
      log.insert(0, ('$name · ${ms(sw)}', result));
    } on Object catch (e) {
      log.insert(0, ('$name failed', '$e'));
    }
    if (!mounted) return;
    setState(() {
      stats = maintenance.stats();
      busy = false;
    });
  }

  Future<String> _fill() async {
    final start = (await db.scratch.keys(reverse: true, limit: 1)).firstOrNull ?? 0;
    final value = 'x' * 1024;
    await db.scratch.putAll({for (var i = 1; i <= 5000; i++) start + i: value});
    return '5,000 values of 1 KiB written in one transaction';
  }

  Future<String> _deleteHalf() async {
    final keys = await db.scratch.keys();
    final removed = await db.scratch.deleteAll([for (var i = 0; i < keys.length; i += 2) keys[i]]);
    return '$removed values deleted, every other one: pages are now half empty and the file keeps its size';
  }

  Future<String> _compact() async {
    final before = diskBytes;
    final report = await maintenance.compact();
    return 'pages ${report.pagesBefore} → ${report.pagesAfter} · on disk ${mb(before)} → ${mb(diskBytes)}';
  }

  Future<String> _checkpoint() async {
    final frames = maintenance.stats().walFrames;
    maintenance.checkpoint(wait: true);
    return '$frames WAL frames copied into the main file';
  }

  Future<String> _integrity() async {
    final r = maintenance.checkIntegrity();
    return 'OK: ${r.collections} collections, ${r.records} records, ${r.treePages} tree pages, '
        '${r.overflowPages} overflow pages, ${r.freePages} free pages';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Maintenance')),
      body: ListView(
        padding: const .fromLTRB(16, 8, 16, 32),
        children: [
          const Explainer(
            'Commits append pages to the write-ahead log (WAL); a background checkpoint copies them into the '
            'main file. Deleted data leaves free pages that new writes reuse; compact() gives them back to the OS.',
          ),
          const SectionTitle('Database file'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatChip('on disk', mb(diskBytes)),
              StatChip('file', mb(fileBytes)),
              StatChip('WAL', mb(walBytes)),
              StatChip('pages', '${stats.pageCount}'),
              StatChip('free pages', '${stats.freePages}'),
              StatChip('WAL frames', '${stats.walFrames}'),
              StatChip('cached pages', '${stats.cachedPages}'),
              StatChip('txn', '${stats.txnId}'),
            ],
          ),
          const SizedBox(height: 16),
          if (busy) const LinearProgressIndicator() else const SizedBox(height: 4),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _action(Icons.add_box_outlined, 'Write 5 MB', () => _run('Write', _fill)),
              _action(Icons.content_cut, 'Delete half', () => _run('Delete half', _deleteHalf)),
              _action(Icons.compress, 'Compact', () => _run('Compact', _compact)),
              _action(Icons.save_alt, 'Checkpoint', () => _run('Checkpoint', _checkpoint)),
              _action(Icons.verified_outlined, 'Check integrity', () => _run('Integrity', _integrity)),
              _action(Icons.cleaning_services_outlined, 'Release memory', () async {
                await _run('Release memory', () async {
                  maintenance.releaseMemory();
                  return 'Page and object caches emptied';
                });
              }),
            ],
          ),
          const SizedBox(height: 12),
          const CodeBlock(
            'final report = await db.maintenance.compact();\n'
            'db.maintenance.checkpoint(wait: true);\n'
            'final health = db.maintenance.checkIntegrity();\n'
            'final stats = db.maintenance.stats();',
            caption: 'CODE',
          ),
          const SectionTitle('Log'),
          if (log.isEmpty) const Text('Try: Write 5 MB → Delete half → Compact'),
          for (final (title, detail) in log)
            ListTile(contentPadding: .zero, dense: true, title: Text(title), subtitle: Text(detail)),
        ],
      ),
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onPressed) =>
      FilledButton.tonalIcon(onPressed: busy ? null : onPressed, icon: Icon(icon), label: Text(label));
}
