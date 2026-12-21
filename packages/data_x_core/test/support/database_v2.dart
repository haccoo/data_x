import 'package:data_x_core/data_x_core.dart';

import 'database.dart' show User;

part 'database_v2.x.dart';

/// The users table with changed indexes: `age` and `tags` dropped, `name` added.
class TestDatabaseV2(final String dir) extends DataXContext {
  this : super(name: 'test', directory: dir);

  EntityTable<User> get users => table<User>();

  @override
  void configure(Indexes ix) {
    ix.unique<User>((x) => x.email);
    ix.index<User>((x) => x.name);
  }

  @override
  DataXSchemas get schemas => _schemas;
}
