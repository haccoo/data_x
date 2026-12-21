import 'package:data_x_flutter/data_x_flutter.dart';

/// A driving license; passengers point to it (forward link only).
class const License({super.id = 0, required final String code, required final String vehicles}) extends Entity<int>;
