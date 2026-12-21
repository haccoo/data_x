import 'package:data_x_flutter/data_x_flutter.dart';

import 'country.dart';

class const City({super.id = 0, required final int countryId, required final String name, final Country? country})
    extends Entity<int>;
