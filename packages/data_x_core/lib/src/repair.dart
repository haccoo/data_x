import 'dart:io';
import 'dart:isolate';

import 'data_x.dart';
import 'errors.dart';
import 'native/native.dart';

/// What `onCorruption` of a `DataXContext` decides about a damaged database.
enum CorruptionAction {
  /// `open()` throws the [CorruptionException]; nothing is changed. The default.
  fail,

  /// The file is fine now (repaired, restored from a backup, or replaced by
  /// your own code): open it again. When that finds damage too, `open()` throws.
  retry,

  /// Keep the damaged file as `<name>.dx.damaged-<date>` and start with an
  /// empty database.
  startEmpty,
}

/// The damaged database `open()` found, as passed to `onCorruption`.
final class DamagedDatabase(
  /// The file. A WAL next to it (`$path-wal`) may hold the newest commits.
  final String path,

  /// What is wrong with it.
  final CorruptionException error,
  final Future<RepairReport> Function() _repair,
) {
  /// Replaces the file with a new database made of every record that can still
  /// be read (see [RepairReport]); return [CorruptionAction.retry] afterwards to
  /// use it. The damaged file is kept as [RepairReport.original].
  ///
  /// Throws a [CorruptionException], and changes nothing, when neither the list of
  /// the tables nor its copy can be read.
  Future<RepairReport> repair() => _repair();
}

/// What a repair saved. Records on damaged pages are gone; everything else is as
/// it was, and the indexes are rebuilt when the database is opened. Records that
/// were saved may point to lost ones (a `carId` without its car).
final class RepairReport({
  /// Records saved and lost per table and box.
  required final Map<String, ({int recovered, int lost})> collections,

  /// Whether part of the list of tables was damaged, so whole tables or boxes may
  /// be missing without being named here.
  required final bool collectionsMissing,

  /// Whether the stored schema version is lost. The data then counts as being of
  /// the context's current version: `onUpgrade` does not run.
  required final bool versionLost,

  /// Where the damaged file was kept.
  required final String original,
}) {
  int get recovered => collections.values.fold(0, (sum, c) => sum + c.recovered);

  int get lost => collections.values.fold(0, (sum, c) => sum + c.lost);

  /// Whether nothing was lost.
  bool get isComplete => lost == 0 && !collectionsMissing;

  @override
  String toString() =>
      'RepairReport(recovered: $recovered, lost: $lost, collectionsMissing: $collectionsMissing, '
      'versionLost: $versionLost, collections: $collections, original: $original)';
}

/// What [DataXContext.onWalRecovery] is told.
final class WalRecoveryReport({
  /// How many of the newest commits are gone, at least (one `write()`, or one write
  /// outside of it, is one commit). 0 when everything could be recovered.
  required final int lostCommits,

  /// The copy of the damaged file, with its WAL next to it (`$original-wal`); null
  /// when nothing was lost.
  required final String? original,
}) {
  @override
  String toString() => 'WalRecoveryReport(lostCommits: $lostCommits, original: $original)';
}

/// Prefix of what follows the file name of a damaged database that was kept.
const damagedSuffix = '.damaged-';

/// Suffixes of the files a repair and a restore work on.
const temporarySuffixes = ['.dx-repair', '.dx-restore'];

/// A free name for the damaged database at [path].
String _nameForDamaged(String path) {
  final now = DateTime.now().toUtc().toIso8601String().substring(0, 19).replaceAll(RegExp('[-:]'), '');
  final name = '$path$damagedSuffix$now';
  var free = name;
  for (var i = 2; File(free).existsSync() || File('$free-wal').existsSync(); i++) {
    free = '$name-$i';
  }
  return free;
}

/// Renames the closed database at [path]; see [CorruptionAction.startEmpty].
void setDamagedAside(String path) => NativeDatabase.setAside(path, _nameForDamaged(path));

/// The damaged databases kept for the one at [path], oldest first, without the WAL
/// files next to them.
Future<List<File>> damagedFilesOf(String path) async {
  final directory = File(path).parent;
  if (!directory.existsSync()) return [];
  final prefix = '${File(path).uri.pathSegments.last}$damagedSuffix';
  final files = await directory.list(followLinks: false).where((f) {
    final name = f.uri.pathSegments.last;
    return f is File && name.startsWith(prefix) && !name.endsWith('-wal');
  }).toList();
  (String, int) age(File f) {
    final [date, ...rest] = f.uri.pathSegments.last.substring(prefix.length).split('-');
    return (date, int.tryParse(rest.join('-')) ?? 1);
  }

  return files.cast<File>()..sort((a, b) {
    final ((dateA, nA), (dateB, nB)) = (age(a), age(b));
    return dateA != dateB ? dateA.compareTo(dateB) : nA.compareTo(nB);
  });
}

/// Deletes what [damagedFilesOf] finds, with the WAL files.
Future<void> deleteDamagedFilesOf(String path) async {
  for (final file in await damagedFilesOf(path)) {
    _deleteDatabase(file.path);
  }
}

void _deleteDatabase(String path) {
  for (final file in [File(path), File('$path-wal')]) {
    if (file.existsSync()) file.deleteSync();
  }
}

/// Repairs the closed database at [path] in place (on a helper isolate).
Future<RepairReport> repairFile(String path, EncryptionKey? key) => Isolate.run(() {
  final repaired = '$path${temporarySuffixes[0]}';
  try {
    final result = NativeDatabase.repair(path, repaired, key);
    final original = _nameForDamaged(path);
    NativeDatabase.replace(path, repaired, key, keep: original);
    final meta = result.collections.remove(metaBox);
    return RepairReport(
      collections: result.collections,
      collectionsMissing: result.missing,
      versionLost: meta == null || meta.lost > 0,
      original: original,
    );
  } finally {
    _deleteDatabase(repaired);
  }
});

/// First half of a restore, while the database at [path] may still be open:
/// copies [backup] next to it and checks every page and the version. Throws, and
/// leaves nothing behind, when it could not be used.
Future<void> prepareRestore(String path, String backup, EncryptionKey? key, int version) => Isolate.run(() async {
  if (FileSystemEntity.identicalSync(path, backup)) {
    throw ArgumentError.value(backup, 'path', 'is the database itself');
  }
  final copy = '$path${temporarySuffixes[1]}';
  try {
    _deleteDatabase(copy);
    Directory(File(path).parent.path).createSync(recursive: true);
    File(backup).copySync(copy);
    // Only there when the backup was opened and not closed.
    if (File('$backup-wal').existsSync()) File('$backup-wal').copySync('$copy-wal');
    verifyDatabaseFile(copy, key, version);
  } catch (_) {
    _deleteDatabase(copy);
    await deleteDamagedFilesOf(copy);
    rethrow;
  }
});

/// Second half: puts the checked copy in the place of the closed database at
/// [path], which stays as `.damaged-…` with [keepDamaged].
Future<void> finishRestore(String path, EncryptionKey? key, {bool keepDamaged = false}) => Isolate.run(() {
  final copy = '$path${temporarySuffixes[1]}';
  try {
    NativeDatabase.replace(path, copy, key, keep: keepDamaged ? _nameForDamaged(path) : null);
  } finally {
    _deleteDatabase(copy);
  }
});
