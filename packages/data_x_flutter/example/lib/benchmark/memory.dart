import 'dart:async';
import 'dart:io';
import 'dart:isolate';

/// Samples the process's resident memory (RSS) on a helper isolate every
/// millisecond, so it keeps sampling while the measured work blocks the
/// calling isolate. Peaks are reported as growth over the RSS when sampling
/// started. Approximate by nature: the Dart heap and native allocators keep
/// freed memory for reuse, so earlier work affects the baseline.
final class RssSampler._(
  final SendPort _commands,
  final ReceivePort _replies,
  final StreamIterator<Object?> _answers,
  final int _baseline,
) {
  static Future<RssSampler> start() async {
    final replies = ReceivePort();
    final answers = StreamIterator<Object?>(replies);
    await Isolate.spawn(_sample, replies.sendPort);
    await answers.moveNext();
    final commands = answers.current! as SendPort;
    final baseline = ProcessInfo.currentRss;
    commands.send(#reset);
    await answers.moveNext(); // sampling from here on
    return RssSampler._(commands, replies, answers, baseline);
  }

  /// Peak growth so far, in MiB.
  Future<double> peak() async {
    _commands.send(#peak);
    return _next();
  }

  /// Peak growth over the whole run, in MiB; ends the helper isolate.
  Future<double> stop() async {
    _commands.send(#stop);
    final peak = await _next();
    _replies.close();
    return peak;
  }

  Future<double> _next() async {
    await _answers.moveNext();
    final sampled = _answers.current! as int;
    final now = ProcessInfo.currentRss;
    final grown = (sampled > now ? sampled : now) - _baseline;
    return (grown < 0 ? 0 : grown) / (1024 * 1024);
  }

  static void _sample(SendPort replies) {
    final commands = ReceivePort();
    replies.send(commands.sendPort);
    var max = 0;
    final timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
      final rss = ProcessInfo.currentRss;
      if (rss > max) max = rss;
    });
    commands.listen((command) {
      final rss = ProcessInfo.currentRss;
      if (rss > max) max = rss;
      switch (command) {
        case #reset:
          max = rss;
          replies.send(max);
        case #peak:
          replies.send(max);
        case #stop:
          replies.send(max);
          timer.cancel();
          commands.close();
      }
    });
  }
}

/// Measures [body] with a sampler running: (result, peak growth in MiB).
Future<(T, double)> withPeak<T>(FutureOr<T> Function() body) async {
  final sampler = await RssSampler.start();
  final T result;
  try {
    result = await body();
  } catch (_) {
    await sampler.stop();
    rethrow;
  }
  return (result, await sampler.stop());
}

/// Total size of the files under [directory], in MiB.
double directoryMib(String directory) {
  var bytes = 0;
  for (final e in Directory(directory).listSync(recursive: true)) {
    if (e is File) bytes += e.lengthSync();
  }
  return bytes / (1024 * 1024);
}
