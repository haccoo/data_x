import 'dart:typed_data';

import 'package:objectbox/objectbox.dart';

/// ObjectBox side of the benchmark: same fields and indexes as BenchUser.
///
/// `objectbox.g.dart` and `objectbox-model.json` next to this file come from
/// objectbox_generator 6.0.0-rc.1, run in a separate package: it needs `build` 4,
/// while data_x_generator (used by this example) needs `build` 5. To
/// regenerate, copy this file into a pure Dart package that depends on
/// `objectbox: 6.0.0-rc.1` and `objectbox_generator: 6.0.0-rc.1`, run
/// `dart run build_runner build` there and copy both files back.
@Entity()
class ObUser {
  @Id(assignable: true)
  int id;
  String name;
  @Unique()
  @Index()
  String email;
  @Index()
  int age;
  List<String> tags;

  ObUser({this.id = 0, required this.name, required this.email, required this.age, this.tags = const []});
}

/// A large binary value (the 1 MiB workloads).
@Entity()
class ObBlob {
  @Id(assignable: true)
  int id;
  @Property(type: PropertyType.byteVector)
  Uint8List data;

  ObBlob({this.id = 0, required this.data});
}
