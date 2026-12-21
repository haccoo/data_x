import 'package:data_x_flutter/data_x_flutter.dart';

import 'car.dart';
import 'country.dart';
import 'license.dart';

/// A passenger of a car. Every relation has its foreign key next to it:
/// `car` ↔ `carId`, `country` ↔ `countryId`, `license` ↔ `licenseId`.
class const Passenger({
  super.id = 0,
  required final int carId,
  required final String name,
  required final int age,
  final int? countryId,
  final int? licenseId,
  final Car? car,
  final Country? country,
  final License? license,
}) extends Entity<int>;
