import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database.dart';
import '../example_classes/product.dart';
import 'widgets.dart';

/// The one index condition a query may start with (runs in the engine).
enum _Where(final String label) {
  none('All'),
  category('Category'),
  price('Price range'),
  name('Name prefix'),
  tag('Tag'),
}

enum _Sort(final String label) {
  none('Key order'),
  priceUp('Price ↑'),
  priceDown('Price ↓'),
  name('Name'),
}

/// Queries over 240 products: index condition → filter → sort → page.
class const QueryPage({super.key, required final Database db}) extends StatefulWidget {
  @override
  State<QueryPage> createState() => _QueryPageState();
}

class _QueryPageState extends State<QueryPage> {
  Database get db => widget.db;

  _Where where = .category;
  Category category = .laptop;
  RangeValues price = const RangeValues(100, 600);
  String prefix = 'Nova';
  String tag = 'sale';
  bool inStock = false;
  _Sort sort = .priceUp;
  int? limit = 20;

  List<Product> rows = [];
  int? count;
  String elapsed = '';

  static const _tags = ['new', 'sale', 'wireless', 'eco', 'bestseller', 'pro'];

  @override
  void initState() {
    super.initState();
    _run();
  }

  Query<Product, QAfterWhere> _where() {
    final q = db.products.query();
    return switch (where) {
      .none => q,
      .category => q.categoryEqualTo(category),
      .price => q.priceBetween(price.start, price.end),
      .name => q.nameStartsWith(prefix),
      .tag => q.tagsElementEqualTo(tag),
    };
  }

  Query<Product, QAfterSort> _query() {
    final where = _where();
    final Query<Product, QAfterFilter> filtered = inStock ? where.filter((p) => p.stock > 0) : where;
    return switch (sort) {
      .none => filtered,
      .priceUp => filtered.sortBy((p) => p.price),
      .priceDown => filtered.sortBy((p) => p.price, descending: true),
      .name => filtered.sortBy((p) => p.name),
    };
  }

  String get _code {
    final lines = ['db.products.query()'];
    switch (where) {
      case .none:
        break;
      case .category:
        lines.add('    .categoryEqualTo(.${category.name})');
      case .price:
        lines.add('    .priceBetween(${price.start.round()}, ${price.end.round()})');
      case .name:
        lines.add("    .nameStartsWith('$prefix')");
      case .tag:
        lines.add("    .tagsElementEqualTo('$tag')");
    }
    if (inStock) lines.add('    .filter((p) => p.stock > 0)');
    switch (sort) {
      case .none:
        break;
      case .priceUp:
        lines.add('    .sortBy((p) => p.price)');
      case .priceDown:
        lines.add('    .sortBy((p) => p.price, descending: true)');
      case .name:
        lines.add('    .sortBy((p) => p.name)');
    }
    lines.add('    .get(${limit == null ? '' : 'limit: $limit'});');
    return lines.join('\n');
  }

  /// Where each step runs, for the explanation under the code.
  String get _plan {
    final engine = where == .none ? 'scan of the whole table' : 'index range read in the engine';
    final dart = [if (inStock) 'filter', if (sort != .none) 'sort'];
    final paging = dart.isEmpty ? 'limit pushed down to the engine' : 'limit applied after ${dart.join(' + ')} in Dart';
    return '$engine · $paging';
  }

  Future<void> _run() async {
    final sw = Stopwatch()..start();
    final found = await _query().get(limit: limit);
    sw.stop();
    // count() without Dart filters reads only index keys (or one counter).
    final counted = inStock ? null : await _where().count();
    if (!mounted) return;
    setState(() {
      rows = found;
      count = counted;
      elapsed = ms(sw);
    });
  }

  /// Shows one product live; the list is read again afterwards.
  Future<void> _open(Product p) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _ProductSheet(db, p.id),
    );
    if (mounted) await _run();
  }

  void _update(VoidCallback change) {
    setState(change);
    _run();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Queries')),
      body: ListView(
        padding: const .fromLTRB(16, 8, 16, 32),
        children: [
          const Explainer(
            'Stages are enforced by types: one index condition (engine) → filter() and sortBy() (Dart) '
            '→ get / count / watch. Change the parts below; 240 products. Tap one to watch it.',
          ),
          const SizedBox(height: 12),
          CodeBlock(_code, caption: 'QUERY'),
          const SizedBox(height: 6),
          Text(_plan, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatChip('time', elapsed),
              StatChip('rows', '${rows.length}'),
              if (count != null) StatChip('count()', '$count'),
            ],
          ),
          const SectionTitle('Index condition · engine'),
          _ChipRow([
            for (final w in _Where.values)
              ChoiceChip(label: Text(w.label), selected: where == w, onSelected: (_) => _update(() => where = w)),
          ]),
          const SizedBox(height: 8),
          _whereEditor(),
          const SectionTitle('Filter, sort, page · Dart'),
          _ChipRow([
            FilterChip(label: const Text('in stock'), selected: inStock, onSelected: (v) => _update(() => inStock = v)),
            const VerticalDivider(),
            for (final s in _Sort.values)
              ChoiceChip(label: Text(s.label), selected: sort == s, onSelected: (_) => _update(() => sort = s)),
          ]),
          const SizedBox(height: 8),
          _ChipRow([
            for (final l in const [10, 20, 50, null])
              ChoiceChip(
                label: Text(l == null ? 'no limit' : 'limit $l'),
                selected: limit == l,
                onSelected: (_) => _update(() => limit = l),
              ),
          ]),
          const SizedBox(height: 8),
          const Divider(),
          for (final p in rows) _ProductTile(p, onTap: () => _open(p)),
        ],
      ),
    );
  }

  Widget _whereEditor() => switch (where) {
    .none => const SizedBox.shrink(),
    .category => _ChipRow([
      for (final c in Category.values)
        FilterChip(label: Text(c.name), selected: category == c, onSelected: (_) => _update(() => category = c)),
    ]),
    .price => Column(
      children: [
        RangeSlider(
          values: price,
          max: 2000,
          divisions: 40,
          labels: RangeLabels('${price.start.round()}', '${price.end.round()}'),
          onChanged: (v) => setState(() => price = v),
          onChangeEnd: (_) => _run(),
        ),
        Text('${price.start.round()} – ${price.end.round()}'),
      ],
    ),
    .name => TextFormField(
      initialValue: prefix,
      decoration: const InputDecoration(labelText: 'Name starts with', border: OutlineInputBorder()),
      onChanged: (v) => _update(() => prefix = v),
    ),
    .tag => Wrap(
      spacing: 8,
      children: [
        for (final t in _tags)
          FilterChip(label: Text(t), selected: tag == t, onSelected: (_) => _update(() => tag = t)),
      ],
    ),
  };
}

/// One horizontally scrolling line of chips.
class const _ChipRow(final List<Widget> children) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: ListView.separated(
      scrollDirection: .horizontal,
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => children[i],
    ),
  );
}

class const _ProductTile(final Product p, {final VoidCallback? onTap}) extends StatelessWidget {
  static const _icons = {
    Category.laptop: Icons.laptop_mac,
    Category.phone: Icons.smartphone,
    Category.audio: Icons.headphones,
    Category.camera: Icons.photo_camera_outlined,
    Category.accessory: Icons.cable,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: .zero,
      onTap: onTap,
      leading: CircleAvatar(child: Icon(_icons[p.category], size: 20)),
      title: Text(p.name),
      subtitle: Text([p.category.name, if (p.tags.isNotEmpty) p.tags.join(' · ')].join('  ·  ')),
      trailing: Column(
        mainAxisAlignment: .center,
        crossAxisAlignment: .end,
        children: [
          Text('€${p.price.toStringAsFixed(2)}', style: const TextStyle(fontWeight: .w600)),
          Text(
            p.stock == 0 ? 'sold out' : '${p.stock} in stock',
            style: TextStyle(fontSize: 12, color: p.stock == 0 ? scheme.error : scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// One product, live: `watchById` shows it, `update` changes the stored one.
class const _ProductSheet(final Database db, final int id) extends StatelessWidget {
  Future<void> _sell() => db.products.update(id, (p) => p.copyWith(stock: p.stock - 1));

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const .fromLTRB(16, 0, 16, 16),
      child: Live<Product?>(() => db.products.query().watchById(id), (context, product) {
        if (product == null) return const SizedBox(height: 120);
        return Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            _ProductTile(product),
            const SizedBox(height: 8),
            FilledButton(onPressed: product.stock == 0 ? null : _sell, child: const Text('Sell one')),
            const SizedBox(height: 12),
            CodeBlock(
              'db.products.query().watchById($id).listen(...);\n\n'
              'await db.products.update(\n'
              '  $id,\n'
              '  (p) => p.copyWith(stock: p.stock - 1),\n'
              ');',
              caption: 'CODE',
            ),
          ],
        );
      }),
    ),
  );
}
