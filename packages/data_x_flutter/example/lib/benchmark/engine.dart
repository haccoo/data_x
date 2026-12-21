import 'dart:typed_data';

import 'bench_user.dart';

/// One database under test. Reads are synchronous where the engine allows it.
abstract interface class BenchEngine {
  String get name;

  /// Whether the engine has secondary indexes (index workloads are skipped otherwise).
  bool get hasIndexes;

  /// Whether the engine can encrypt its files (encrypted workloads are skipped otherwise).
  bool get canEncrypt;

  /// Whether the engine can shrink its files (compaction is skipped otherwise).
  bool get canCompact;

  /// How committed writes reach the disk and other settings, shown in the report.
  String get notes;

  /// Opens (creating if needed) the database in [directory].
  Future<void> open(String directory, {bool encrypted = false});

  /// Inserts or replaces [users] in one transaction.
  Future<void> putAll(List<BenchUser> users);

  /// Inserts or replaces one user in its own committed transaction.
  Future<void> put(BenchUser user);

  BenchUser? get(int id);

  /// Reads every user into memory (objects built, not just counted); returns how many.
  int readAll();

  BenchUser? findByEmail(String email);

  int countAgeBetween(int lower, int upper);

  /// Deletes [ids] in one transaction.
  Future<void> deleteAll(List<int> ids);

  /// Shrinks the files to the data in use.
  Future<void> compact();

  /// Stores [blobs] in one transaction.
  Future<void> putBlobs(Map<int, Uint8List> blobs);

  /// Reads every blob into memory; returns their total size in bytes.
  int readBlobs();

  Future<void> close();
}
