import 'dart:async';

import 'package:data_x_core/data_x_core.dart';

import 'database.dart' show User;

part 'database_v3.x.dart';

/// The users table whose `name` became unique.
class TestDatabaseV3(
  final String dir, {
  final int schemaVersion = 2,
  final FutureOr<void> Function(TestDatabaseV3 db)? upgrade,
}) extends DataXContext {
  this : super(name: 'test', version: schemaVersion, directory: dir);

  EntityTable<User> get users => table<User>();

  @override
  void configure(Indexes ix) {
    ix.unique<User>((x) => x.email);
    ix.unique<User>((x) => x.name);
  }

  @override
  FutureOr<void> onUpgrade(int fromVersion, int toVersion) => upgrade?.call(this);

  @override
  DataXSchemas get schemas => _schemas;
}
