import 'package:data_x_flutter/data_x_flutter.dart';

import 'city.dart';

/// A country and its cities (`cities` is a backlink through `City.countryId`).
class const Country({
  super.id = 0,
  required final String name,
  required final String flag,
  final List<City> cities = const [],
}) extends Entity<int>;
