import 'dart:math';
import 'dart:typed_data';

import 'package:data_x_flutter/data_x_flutter.dart';

part 'bench_user.x.dart';

/// The record every engine stores in the benchmark.
class const BenchUser(
  final String name, {
  super.id = 0,
  required final String email,
  required final int age,
  final List<String> tags = const [],
}) extends Entity<int>;

/// A large binary value (the 1 MiB workloads).
class const BenchBlob(final Uint8List data, {super.id = 0}) extends Entity<int>;

/// data_x side of the benchmark: tables (users with a unique email and an age
/// index, blobs) and the same data as boxes.
class BenchDatabase(final String dir, String name, {super.durability, super.encryption}) extends DataXContext {
  this : super(name: name, directory: dir, manageLifecycle: false);

  EntityTable<BenchUser> get users => table<BenchUser>();
  EntityTable<BenchBlob> get blobs => table<BenchBlob>();
  Box<int, BenchUser> get userBox => box<int, BenchUser>('users');
  Box<int, Uint8List> get blobBox => box<int, Uint8List>('blobs');

  @override
  void configure(Indexes ix) {
    ix.unique<BenchUser>((x) => x.email);
    ix.index<BenchUser>((x) => x.age);
  }

  @override
  DataXSchemas get schemas => _schemas;
}

const _tagPool = ['flutter', 'dart', 'rust', 'db', 'mobile', 'desktop', 'web'];

/// [count] values of [size] bytes with ids 1..[count] (contents differ per id).
Map<int, Uint8List> benchBlobs(int count, int size) => {
  for (var i = 1; i <= count; i++) i: Uint8List(size)..fillRange(0, size, i),
};

/// Deterministic test data: ids 1..[count].
List<BenchUser> benchUsers(int count, {int seed = 42}) {
  final random = Random(seed);
  return [
    for (var i = 1; i <= count; i++)
      BenchUser(
        'User number $i',
        id: i,
        email: 'user$i@example.com',
        age: 18 + random.nextInt(63),
        tags: [for (var t = random.nextInt(4); t > 0; t--) _tagPool[random.nextInt(_tagPool.length)]],
      ),
  ];
}
