// Draws the README's benchmark charts and fills its tables from measured results.
//
//   dart run tool/benchmark_charts.dart [results.json ...]
//
// Given the results of one or more runs (each writes packages/data_x_flutter/
// example/build/benchmark/results.json: copy it away in between), their medians
// go to assets/benchmark/results.json first. From that file it writes
// assets/benchmark/<chart>-{light,dark}.svg and the numbers in the tables of the
// root README.md.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Row order of every chart.
const _engines = ['Hive CE', 'data_x Box', 'data_x Table', 'ObjectBox'];

typedef _Panel = ({String metric, String title});
typedef _Chart = ({String file, String title, String subtitle, List<_Panel> panels});

const _charts = <_Chart>[
  (
    file: 'speed',
    title: 'Speed',
    subtitle: '10,000 objects · time in ms · lower is better',
    panels: [
      (metric: 'Batch write', title: 'Batch write (10,000)'),
      (metric: 'Open & read', title: 'Open and read (10,000)'),
      (metric: 'Random reads', title: 'Random reads (1,000)'),
      (metric: 'Individual writes', title: 'Individual writes (200)'),
    ],
  ),
  (
    file: 'operations',
    title: 'Queries and updates',
    subtitle: '10,000 objects · time in ms · lower is better',
    panels: [
      (metric: 'Get every id', title: 'Get every id in order (10,000)'),
      (metric: 'Find by unique email', title: 'Lookups by unique email (1,000)'),
      (metric: 'Count age ranges', title: 'Counts over an age range (100)'),
      (metric: 'Update all (one transaction)', title: 'Update all (10,000)'),
      (metric: 'Delete half (one transaction)', title: 'Delete half (5,000)'),
      (metric: 'Individual writes, issued concurrently', title: 'Individual writes, issued at once (200)'),
    ],
  ),
  (
    file: 'encryption',
    title: 'Encryption, large values and compaction',
    subtitle: 'Time in ms · lower is better',
    panels: [
      (metric: 'Encrypted batch write', title: 'Encrypted batch write (10,000)'),
      (metric: 'Encrypted open & read', title: 'Encrypted open and read (10,000)'),
      (metric: '1 MiB batch write', title: 'Batch write (32 × 1 MiB)'),
      (metric: '1 MiB reopen', title: 'Reopen and read (32 × 1 MiB)'),
      (metric: 'Compaction time', title: 'Compaction after deleting half'),
    ],
  ),
  (
    file: 'memory',
    title: 'Memory and file size',
    subtitle: '10,000 objects · size in MB · lower is better',
    panels: [
      (metric: 'Batch write peak', title: 'Batch write, peak memory growth'),
      (metric: 'Open and read peak', title: 'Open and read, peak memory growth'),
      (metric: 'Open peak', title: 'Open, peak memory growth'),
      (metric: 'Compaction peak memory', title: 'Compaction, peak memory growth'),
      (metric: 'Database size', title: 'Database size'),
      (metric: 'Database size after deleting half + compaction', title: 'Size after deleting half + compaction'),
    ],
  ),
];

/// Row of each metric in the README's tables.
const _rows = {
  'Batch write': 'Batch write (10,000 objects, one transaction)',
  'Open & read': 'Open & read all 10,000',
  'Random reads': '1,000 random reads',
  'Individual writes': '200 individual writes (each its own transaction)',
  'Encrypted batch write': 'Encrypted batch write',
  'Encrypted open & read': 'Encrypted open & read',
  'Compaction time': 'Compaction time',
  'Compaction peak memory': 'Compaction peak memory (MB)',
  '1 MiB batch write': '32 × 1 MiB batch write',
  '1 MiB reopen': '32 × 1 MiB reopen & read',
  'Batch write peak': 'Batch write peak memory (MB)',
  'Open peak': 'Open peak memory (MB)',
  'Open and read peak': 'Open & read peak memory (MB)',
  'Database size': 'Database size (MB)',
  'Get every id': 'Get every id in order (10,000)',
  'Find by unique email': '1,000 lookups by unique email',
  'Count age ranges': '100 counts over an age range (index)',
  'Update all (one transaction)': 'Update all 10,000 (one transaction)',
  'Individual writes, issued concurrently': '200 individual writes, issued at once',
  'Delete half (one transaction)': 'Delete half (one transaction)',
  'Database size after deleting half + compaction': 'Size after deleting half + compaction (MB)',
};

/// Bar colors checked for color blindness and contrast on their surface: gold
/// (the logo's) for data_x, green for the best value, gray for the others.
typedef _Theme = ({
  String surface,
  String border,
  String track,
  String ink,
  String muted,
  String best,
  String bestText,
  String own,
  String other,
});

const _themes = <String, _Theme>{
  'light': (
    surface: '#FFFFFF',
    border: '#DDE1E8',
    track: '#F0F2F6',
    ink: '#14171F',
    muted: '#5B6474',
    best: '#157A3C',
    bestText: '#157A3C',
    own: '#B98A2E',
    other: '#98A1B2',
  ),
  'dark': (
    surface: '#0F1218',
    border: '#2A303C',
    track: '#1B202A',
    ink: '#F2F0EA',
    muted: '#A0A8B7',
    best: '#12843F',
    bestText: '#4CC27C',
    own: '#C2913A',
    other: '#667085',
  ),
};

const _width = 860.0, _pad = 28.0, _gap = 40.0;
const _columnWidth = (_width - 2 * _pad - _gap) / 2;
const _labelWidth = 92.0, _valueWidth = 84.0, _trackWidth = _columnWidth - _labelWidth - _valueWidth;
const _headerHeight = 84.0, _titleHeight = 26.0, _rowHeight = 21.0, _barHeight = 12.0, _panelGap = 24.0;

void main(List<String> args) {
  final root = File.fromUri(Platform.script).parent.parent.path;
  final data = File('$root/assets/benchmark/results.json');
  if (args.isNotEmpty) {
    data.parent.createSync(recursive: true);
    data.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(_median(args))}\n');
  }
  final json = jsonDecode(data.readAsStringSync()) as Map<String, Object?>;
  final values = <String, Map<String, double?>>{};
  final units = <String, String>{};
  for (final r in (json['results']! as List).cast<Map<String, Object?>>()) {
    final metric = r['metric']! as String;
    units[metric] = r['unit']! as String;
    (values[metric] ??= {})[r['engine']! as String] = (r['value'] as num?)?.toDouble();
  }

  final drawn = {for (final c in _charts) ...c.panels.map((p) => p.metric)};
  final missing = drawn.difference(values.keys.toSet()), extra = values.keys.toSet().difference(drawn);
  if (missing.isNotEmpty || extra.isNotEmpty) {
    stderr.writeln('error: metrics without results: $missing, results without a chart: $extra');
    exitCode = 1;
    return;
  }

  _fillTables(File('$root/README.md'), values);
  stdout.writeln('updated README.md');
  for (final chart in _charts) {
    for (final MapEntry(key: name, value: theme) in _themes.entries) {
      final file = File('${data.parent.path}/${chart.file}-$name.svg');
      file.writeAsStringSync(_draw(chart, theme, values, units));
      stdout.writeln('wrote ${file.path.substring(root.length + 1)}');
    }
  }
}

/// The runs in [files] as one: the median of every value.
Map<String, Object?> _median(List<String> files) {
  final runs = [for (final f in files) jsonDecode(File(f).readAsStringSync()) as Map<String, Object?>];
  List<Map<String, Object?>> results(Map<String, Object?> run) => (run['results']! as List).cast();
  final first = results(runs.first);
  return {
    ...runs.first,
    'runs': runs.length,
    'results': [
      for (final (i, r) in first.indexed)
        {
          ...r,
          'value': _middle([
            for (final run in runs)
              switch (results(run)[i]) {
                final o when o['metric'] == r['metric'] && o['engine'] == r['engine'] =>
                  (o['value'] as num?)?.toDouble(),
                _ => throw FormatException('the runs hold different results: ${r['metric']}'),
              },
          ]),
        },
    ],
  };
}

double? _middle(List<double?> values) {
  final v = values.nonNulls.toList()..sort();
  if (v.isEmpty) return null;
  return (v[(v.length - 1) ~/ 2] + v[v.length ~/ 2]) / 2;
}

/// Puts [values] into the tables of the root README, the best of each row in bold
/// green (GitHub has no other way to color text than math).
void _fillTables(File readme, Map<String, Map<String, double?>> values) {
  var text = readme.readAsStringSync();
  for (final MapEntry(key: metric, value: label) in _rows.entries) {
    final row = RegExp('^\\| ${RegExp.escape(label)} \\|.*\$', multiLine: true);
    if (row.allMatches(text).length != 1) throw StateError('README.md needs one table row "$label"');
    final cells = [for (final e in _engines) values[metric]![e]];
    final shown = [for (final v in cells) v == null ? '—' : _number(v)];
    // By what the reader sees: equal numbers are equally good.
    final best = cells.nonNulls.map((v) => double.parse(_number(v))).reduce(min);
    text = text.replaceFirst(
      row,
      '| $label | ${[for (final s in shown) double.tryParse(s) == best ? r'$\color{green}{\text{'
                  '${_bold(s)}'
                  r'}}\Rule{0pt}{1em}{0.4em}$' : s].join(' | ')} |',
    );
  }
  readme.writeAsStringSync(text);
}

String _bold(String number) =>
    number.replaceAllMapped(RegExp('[0-9]'), (d) => String.fromCharCode(0x1D7EC + int.parse(d[0]!)));

String _number(double value) => value.toStringAsFixed(value < 9.995 ? 2 : 1);

String _draw(_Chart chart, _Theme theme, Map<String, Map<String, double?>> values, Map<String, String> units) {
  final panelHeight = _titleHeight + _engines.length * _rowHeight;
  final rows = (chart.panels.length / 2).ceil();
  final body = StringBuffer();
  final cut = <String>[];
  for (final (i, panel) in chart.panels.indexed) {
    final x = _pad + (i.isOdd ? _columnWidth + _gap : 0);
    final y = _headerHeight + (i ~/ 2) * (panelHeight + _panelGap);
    if (_drawPanel(body, panel, x, y, theme, values[panel.metric]!, units[panel.metric]!) case final engine?) {
      cut.add('$engine in “${panel.title}”');
    }
  }
  final bottom = _headerHeight + rows * panelHeight + (rows - 1) * _panelGap;
  if (cut.isNotEmpty) {
    body.writeln(
      '<text x="$_pad" y="${_n(bottom + 24)}" class="note">'
      'Bar cut short to keep the others readable: ${_escape(cut.join(', '))}. The label shows the exact value.</text>',
    );
  }
  final height = bottom + (cut.isEmpty ? 24 : 42);

  final summary = [
    for (final p in chart.panels)
      '${p.title}: ${_engines.map((e) => '$e ${_label(values[p.metric]![e], units[p.metric]!)}').join(', ')}',
  ].join('. ');
  // Legend, laid out from the right edge.
  final legend = StringBuffer();
  var right = _width - _pad;
  for (final (label, color, width) in [
    ('Others', theme.other, 40.0),
    ('data_x', theme.own, 40.0),
    ('Best', theme.best, 26.0),
  ]) {
    right -= width;
    legend.writeln('<text x="${_n(right)}" y="38" class="muted">$label</text>');
    legend.writeln('<rect x="${_n(right - 16)}" y="28.5" width="10" height="10" rx="2.5" fill="$color"/>');
    right -= 34;
  }

  return '''
<svg xmlns="http://www.w3.org/2000/svg" width="${_n(_width)}" height="${_n(height)}" viewBox="0 0 ${_n(_width)} ${_n(height)}" role="img" aria-labelledby="t d">
<title id="t">${_escape(chart.title)}</title>
<desc id="d">${_escape(summary)}.</desc>
<style>
text { font: 12px system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif; fill: ${theme.ink}; }
.h { font-size: 17px; font-weight: 700; }
.p { font-size: 13px; font-weight: 600; }
.own { font-weight: 600; }
.muted, .note { fill: ${theme.muted}; }
.note { font-size: 11px; }
.v { font-variant-numeric: tabular-nums; }
.best { font-weight: 700; fill: ${theme.bestText}; }
</style>
<rect x="0.5" y="0.5" width="${_n(_width - 1)}" height="${_n(height - 1)}" rx="12" fill="${theme.surface}" stroke="${theme.border}"/>
<text x="$_pad" y="38" class="h">${_escape(chart.title)}</text>
<text x="$_pad" y="58" class="muted">${_escape(chart.subtitle)}</text>
$legend$body</svg>
''';
}

/// Draws one metric; returns the engine whose bar was cut short, if any.
String? _drawPanel(
  StringBuffer out,
  _Panel panel,
  double x,
  double y,
  _Theme theme,
  Map<String, double?> values,
  String unit,
) {
  final sorted = values.values.nonNulls.toList()..sort();
  final best = sorted.first;
  // One value dwarfing the rest (> 20×) would leave them without visible bars:
  // it fills the track (said in a note below), the others keep a common scale.
  final cut = sorted.length > 2 && sorted.last > 20 * sorted[sorted.length - 2];
  final scale = cut ? sorted[sorted.length - 2] * 2.5 : sorted.last;

  out.writeln('<text x="${_n(x)}" y="${_n(y + 12)}" class="p">${_escape(panel.title)}</text>');
  for (final (i, engine) in _engines.indexed) {
    final own = engine.startsWith('data_x');
    final value = values[engine];
    final middle = y + _titleHeight + i * _rowHeight + _rowHeight / 2;
    final top = middle - _barHeight / 2;
    final track = x + _labelWidth;
    out.writeln('<text x="${_n(x)}" y="${_n(middle + 4)}" class="${own ? 'own' : 'muted'}">$engine</text>');
    if (value == null) {
      out.writeln('<text x="${_n(track)}" y="${_n(middle + 4)}" class="note">not supported</text>');
      continue;
    }
    final isBest = _number(value) == _number(best);
    final width = max(2.0, min(value / scale, 1) * _trackWidth);
    final color = isBest
        ? theme.best
        : own
        ? theme.own
        : theme.other;
    out
      ..writeln(_bar(track, top, _trackWidth, theme.track))
      ..writeln(_bar(track, top, width, color));
    out.writeln(
      '<text x="${_n(track + _trackWidth + 10)}" y="${_n(middle + 4)}" class="v${isBest ? ' best' : ''}">'
      '${_label(value, unit)}</text>',
    );
  }
  return cut ? _engines.firstWhere((e) => values[e] == sorted.last) : null;
}

/// A bar with both ends rounded.
String _bar(double x, double y, double width, String color) =>
    '<rect x="${_n(x)}" y="${_n(y)}" width="${_n(width)}" height="${_n(_barHeight)}" '
    'rx="${_n(min(4.0, width / 2))}" fill="$color"/>';

/// The precision of the README's tables.
String _label(double? value, String unit) => value == null ? 'not supported' : '${_number(value)} $unit';

/// A coordinate without needless decimals.
String _n(num v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

String _escape(String text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;');
