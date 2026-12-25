import 'package:data_x_core/data_x_core.dart';

part 'boxes_only.x.dart';

/// Only values that need no generated codec.
class BoxesOnly(final String dir) extends DataXContext {
  this : super(name: 'boxes', directory: dir);

  SingleBox<String> get token => singleBox<String>('token');
  Box<String, int> get counters => box<String, int>('counters');

  @override
  DataXSchemas get schemas => _schemas;
}
