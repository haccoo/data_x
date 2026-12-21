import 'dart:math';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database.dart';
import '../example_classes/account.dart';
import 'widgets.dart';

/// Thrown inside a transfer to roll it back.
final class TransferFailed(final String reason) implements Exception {
  @override
  String toString() => reason;
}

String euro(int cents) => '€${(cents / 100).toStringAsFixed(2)}';

/// Transactions: transfers commit all or nothing; watch streams show the result.
class const TransactionsPage({super.key, required final Database db}) extends StatefulWidget {
  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  Database get db => widget.db;

  int fromId = 1;
  int toId = 2;
  int amount = 10000;
  bool crash = false;
  String? lastResult;

  /// Moves [cents] from one account to another in one transaction.
  Future<void> transfer(int from, int to, int cents, {bool crashAfterDebit = false}) => db.write(() async {
    final source = (await db.accounts.query().getById(from))!;
    if (source.balance < cents) throw TransferFailed('${source.owner} has only ${euro(source.balance)}');
    await db.accounts.put(source.copyWith(balance: source.balance - cents));
    if (crashAfterDebit) throw TransferFailed('Crashed after the debit');
    final target = (await db.accounts.query().getById(to))!;
    await db.accounts.put(target.copyWith(balance: target.balance + cents));
    await db.transfers.put(Transfer(fromId: from, toId: to, amount: cents, at: DateTime.now()));
  });

  Future<void> _transfer() async {
    if (fromId == toId) return toast(context, 'Pick two different accounts');
    try {
      await transfer(fromId, toId, amount, crashAfterDebit: crash);
      setState(() => lastResult = 'Committed: ${euro(amount)} moved');
    } on TransferFailed catch (e) {
      setState(() => lastResult = 'Rolled back: $e. No balance changed.');
    }
  }

  /// Many transfers at once: each its own transaction, queued by data_x.
  Future<void> _storm() async {
    final random = Random();
    var ok = 0;
    var failed = 0;
    final sw = Stopwatch()..start();
    await Future.wait([
      for (var i = 0; i < 50; i++)
        () async {
          final from = 1 + random.nextInt(3);
          final to = 1 + (from + random.nextInt(2)) % 3;
          try {
            await transfer(from, to, 100 * (1 + random.nextInt(200)));
            ok++;
          } on TransferFailed {
            failed++;
          }
        }(),
    ]);
    sw.stop();
    setState(() => lastResult = '50 concurrent transfers in ${ms(sw)}: $ok committed, $failed rolled back');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Transactions & watch')),
      body: ListView(
        padding: const .fromLTRB(16, 8, 16, 32),
        children: [
          const Explainer(
            'Everything inside db.write(() async { ... }) is one transaction: an exception rolls back every '
            'write in it. The balances below come from watch streams; their total never changes.',
          ),
          const SizedBox(height: 12),
          // Query.watch() re-runs the query after every commit that touches the table.
          Live<List<Account>>(() => db.accounts.query().watch(), (context, data) {
            final accounts = data ?? const <Account>[];
            final total = accounts.fold(0, (sum, a) => sum + a.balance);
            return Column(
              children: [
                Row(
                  children: [
                    for (final a in accounts)
                      Expanded(
                        child: Card(
                          child: Padding(
                            padding: const .symmetric(vertical: 14, horizontal: 8),
                            child: Column(
                              children: [
                                Text(a.owner, style: Theme.of(context).textTheme.labelLarge),
                                const SizedBox(height: 4),
                                FittedBox(child: Text(euro(a.balance), style: Theme.of(context).textTheme.titleLarge)),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Total ${euro(total)}',
                  key: const ValueKey('total'),
                  style: TextStyle(color: scheme.primary),
                ),
              ],
            );
          }),
          const SectionTitle('Transfer'),
          Row(
            children: [
              Expanded(child: _accountPicker('From', fromId, (v) => setState(() => fromId = v))),
              const Padding(padding: .symmetric(horizontal: 8), child: Icon(Icons.arrow_forward)),
              Expanded(child: _accountPicker('To', toId, (v) => setState(() => toId = v))),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final cents in const [1000, 10000, 50000, 200000])
                ChoiceChip(
                  label: Text(euro(cents)),
                  selected: amount == cents,
                  onSelected: (_) => setState(() => amount = cents),
                ),
            ],
          ),
          SwitchListTile(
            contentPadding: .zero,
            title: const Text('Crash after the debit'),
            subtitle: const Text('Throws between taking the money and paying it in'),
            value: crash,
            onChanged: (v) => setState(() => crash = v),
          ),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _transfer,
                  icon: const Icon(Icons.send),
                  label: const Text('Transfer'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _storm,
                  icon: const Icon(Icons.bolt),
                  label: const Text('50 at once'),
                ),
              ),
            ],
          ),
          if (lastResult != null) ...[
            const SizedBox(height: 8),
            Explainer(lastResult!, icon: lastResult!.startsWith('Rolled') ? Icons.undo : Icons.check_circle_outline),
          ],
          const SizedBox(height: 12),
          const CodeBlock(
            'await db.write(() async {\n'
            '  final from = (await db.accounts.query().getById(a))!;\n'
            '  if (from.balance < cents) throw TransferFailed(...);\n'
            '  await db.accounts.put(from.copyWith(balance: from.balance - cents));\n'
            '  // an exception here undoes the line above\n'
            '  final to = (await db.accounts.query().getById(b))!;\n'
            '  await db.accounts.put(to.copyWith(balance: to.balance + cents));\n'
            '  await db.transfers.put(Transfer(...));\n'
            '});',
            caption: 'CODE',
          ),
          SectionTitle(
            'History',
            trailing: Live<int>(
              () => db.transfers.query().watch().map((t) => t.length),
              (context, count) => Text('${count ?? 0} transfers'),
            ),
          ),
          Live<List<Transfer>>(() => db.transfers.query().reversed().watch(limit: 8), (context, data) {
            final rows = data ?? const <Transfer>[];
            if (rows.isEmpty) return const Text('No transfers yet');
            return Column(
              children: [
                for (final t in rows)
                  ListTile(
                    dense: true,
                    contentPadding: .zero,
                    leading: const Icon(Icons.swap_horiz),
                    title: Text('${_owner(t.fromId)} → ${_owner(t.toId)}'),
                    trailing: Text(euro(t.amount)),
                    subtitle: Text(
                      '${t.at.hour.toString().padLeft(2, '0')}:${t.at.minute.toString().padLeft(2, '0')}:'
                      '${t.at.second.toString().padLeft(2, '0')}',
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }

  static String _owner(int id) => const {1: 'Alice', 2: 'Bob', 3: 'Carol'}[id] ?? '#$id';

  Widget _accountPicker(String label, int value, ValueChanged<int> onChanged) => DropdownButtonFormField<int>(
    initialValue: value,
    decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    items: [
      for (final id in const [1, 2, 3]) DropdownMenuItem(value: id, child: Text(_owner(id))),
    ],
    onChanged: (v) => onChanged(v!),
  );
}
