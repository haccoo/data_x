import 'package:data_x_flutter/data_x_flutter.dart';

enum Category { laptop, phone, audio, camera, accessory }

/// A shop product for the query scenario. Indexed: `category`, `price`,
/// `name` (prefix search) and `tags` (one index entry per tag).
class const Product({
  super.id = 0,
  required final String name,
  required final Category category,
  required final double price,
  required final int stock,
  final List<String> tags = const [],
}) extends Entity<int>;
