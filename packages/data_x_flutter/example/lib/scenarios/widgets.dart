import 'package:material_ui/material_ui.dart';

/// A short explanation shown at the top of a scenario.
class const Explainer(final String text, {super.key, final IconData icon = Icons.lightbulb_outline})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const .all(12),
        child: Row(
          crossAxisAlignment: .start,
          children: [
            Icon(icon, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(text, style: TextStyle(color: scheme.onSecondaryContainer)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Dart code a scenario runs, in a monospace block.
class const CodeBlock(final String code, {super.key, final String? caption}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const .all(12),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: .circular(12)),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          if (caption != null) ...[
            Text(caption!, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.primary)),
            const SizedBox(height: 6),
          ],
          // Lines keep their layout: long ones scroll sideways instead of wrapping.
          SingleChildScrollView(
            scrollDirection: .horizontal,
            child: Text(
              code,
              softWrap: false,
              style: TextStyle(
                fontFamily: 'Menlo',
                fontFamilyFallback: const ['monospace', 'Courier'],
                fontSize: 12.5,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A section title inside a scenario page.
class const SectionTitle(final String text, {super.key, final Widget? trailing}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const .only(top: 20, bottom: 8),
    child: Row(
      children: [
        Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
        ?trailing,
      ],
    ),
  );
}

/// A small label/value pill (timings, counts).
class const StatChip(final String label, final String value, {super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const .symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: .circular(20)),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label  ',
              style: TextStyle(color: scheme.onPrimaryContainer.withValues(alpha: 0.7)),
            ),
            TextSpan(
              text: value,
              style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: .w600),
            ),
          ],
        ),
        style: Theme.of(context).textTheme.labelMedium,
      ),
    );
  }
}

/// Rebuilds with the latest value of a watch stream. The stream is created
/// here, once per widget, because watch streams take a single listener and
/// list items may be rebuilt.
class const Live<T>(
  final Stream<T> Function() watch,
  final Widget Function(BuildContext context, T? value) builder, {
  super.key,
}) extends StatefulWidget {
  @override
  State<Live<T>> createState() => _LiveState<T>();
}

class _LiveState<T> extends State<Live<T>> {
  late final Stream<T> _stream = widget.watch();

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<T>(stream: _stream, builder: (context, snapshot) => widget.builder(context, snapshot.data));
}

/// Milliseconds with two decimals.
String ms(Stopwatch sw) => '${(sw.elapsedMicroseconds / 1000).toStringAsFixed(2)} ms';

/// Shows [message] in a snack bar.
void toast(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message), behavior: .floating));
