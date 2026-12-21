import 'package:data_x_flutter/data_x_flutter.dart';

import 'passenger.dart';

/// A car and its passengers (`passengers` is loaded with `includePassengers()`).
class const Car({
  super.id = 0,
  required final String name,
  required final String model,
  final List<Passenger> passengers = const [],
}) extends Entity<int>;
