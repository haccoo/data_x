import 'package:data_x_flutter/data_x_flutter.dart';

import '../example_classes/account.dart';
import '../example_classes/car.dart';
import '../example_classes/city.dart';
import '../example_classes/country.dart';
import '../example_classes/license.dart';
import '../example_classes/note.dart';
import '../example_classes/passenger.dart';
import '../example_classes/product.dart';
import '../example_classes/settings.dart';

part 'database.x.dart';

/// The example app's database: one context, every scenario's tables and boxes.
class Database([final String? path]) extends DataXContext {
  this : super(name: 'data_x_examples', version: 1, directory: path);

  // Relations scenario.
  EntityTable<Car> get cars => table<Car>();
  EntityTable<Passenger> get passengers => table<Passenger>();
  EntityTable<Country> get countries => table<Country>();
  EntityTable<City> get cities => table<City>();
  EntityTable<License> get licenses => table<License>();

  // Query scenario.
  EntityTable<Product> get products => table<Product>();

  // Transactions scenario.
  EntityTable<Account> get accounts => table<Account>();
  EntityTable<Transfer> get transfers => table<Transfer>();

  // Box scenario: one object without a key, dynamic values under String keys,
  // typed values under int keys.
  SingleBox<Settings> get settings => singleBox<Settings>('app_settings');
  Box<String, dynamic> get cache => box<String, dynamic>('cache');
  Box<int, Note> get notes => box<int, Note>('notes');

  // Which demo data was written (see seed.dart).
  SingleBox<int> get seed => singleBox<int>('seed');

  // Maintenance scenario: throwaway records to grow and shrink the file.
  Box<int, String> get scratch => box<int, String>('scratch');

  @override
  void configure(Indexes ix) {
    ix.index<Product>((x) => x.category);
    ix.index<Product>((x) => x.price);
    ix.index<Product>((x) => x.name);
    ix.index<Product>((x) => x.tags);
    ix.index<Transfer>((x) => x.at);
  }

  @override
  DataXSchemas get schemas => _schemas;
}
