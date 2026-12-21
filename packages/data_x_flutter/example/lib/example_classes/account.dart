import 'package:data_x_flutter/data_x_flutter.dart';

/// A bank account; amounts are in cents so sums stay exact.
class const Account({super.id = 0, required final String owner, required final int balance}) extends Entity<int>;

/// One completed transfer between two accounts.
class const Transfer({
  super.id = 0,
  required final int fromId,
  required final int toId,
  required final int amount,
  required final DateTime at,
}) extends Entity<int>;
