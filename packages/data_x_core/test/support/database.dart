import 'dart:async';
import 'dart:typed_data';

import 'package:data_x_core/data_x_core.dart';

part 'database.x.dart';

enum Role { admin, member, guest }

/// A value class stored inside entities and in a box.
class const Address(final String city, {final String? zip});

/// Every supported field type.
class const Person(
  final String name, {
  super.id = 0,
  required final String email,
  final int? age,
  final Role role = Role.member,
  final List<String> tags = const [],
  final Address? address,
  final List<Address> history = const [],
  final Map<String, int> scores = const {},
  final DateTime? born,
  final Uint8List? avatar,
  final String? nickname,
  final Set<int> lucky = const {},
  final Object? extra,
}) extends Entity<int> {
  /// Not a constructor parameter: computed, not stored.
  String get display => '$name <$email>';
}

class const User({
  super.id = 0,
  required final String email,
  required final String name,
  final int? age,
  final List<String> tags = const [],
}) extends Entity<int>;

/// Backlink: every Member whose `teamId` is this team's id.
class const Team({super.id = 0, required final String title, final List<Member> members = const []})
    extends Entity<int>;

/// Forward link through `teamId`.
class const Member({super.id = 0, required final int teamId, required final String nick, final Team? team})
    extends Entity<int>;

/// String ids, given by the caller.
class const Customer({required super.id, required final String name, final List<Invoice> invoices = const []})
    extends Entity<String>;

class const Invoice({
  super.id = 0,
  required final String customerId,
  required final double total,
  final Customer? customer,
}) extends Entity<int>;

/// Nested relations: car → passengers → (country → cities, license).
class const Car({super.id = 0, required final String name, final List<Passenger> passengers = const []})
    extends Entity<int>;

class const Passenger({
  super.id = 0,
  required final String name,
  required final int carId,
  final int? countryId,
  final int? licenseId,
  final Car? car,
  final Country? country,
  final License? license,
}) extends Entity<int>;

class const Country({super.id = 0, required final String name, final List<City> cities = const []}) extends Entity<int>;

class const City({super.id = 0, required final String name, required final int countryId, final Country? country})
    extends Entity<int>;

class const License({super.id = 0, required final String code}) extends Entity<int>;

/// A base entity, not a table itself: `configure` declares an index and an
/// ignored field on it, and both apply to every table that extends it.
abstract class const Audited({super.id = 0, required final DateTime createdAt, final String? editedBy})
    extends Entity<int>;

class const Article({
  super.id = 0,
  required super.createdAt,
  super.editedBy,
  required final String title,
  final String draft = '',
}) extends Audited;

class const Remark({super.id = 0, required super.createdAt, super.editedBy, required final String text})
    extends Audited;

/// A box value whose ignored field sits between stored positional ones.
class const Sketch(final String text, [final int cursor = -1, final String? author]);

/// Only used in a [SingleBox].
class const Preferences({
  final bool darkMode = false,
  final String language = 'en',
  final int? fontSize,
  final List<String> pinned = const [],
});

class TestDatabase(
  final String dir, {
  final int schemaVersion = 1,
  final FutureOr<void> Function(TestDatabase db, int from, int to)? upgrade,
  super.durability,
  super.encryption,
}) extends DataXContext {
  this : super(name: 'test', version: schemaVersion, directory: dir);

  EntityTable<Person> get people => table<Person>();
  EntityTable<User> get users => table<User>();
  EntityTable<Team> get teams => table<Team>();
  EntityTable<Member> get members => table<Member>();
  EntityTable<Customer> get customers => table<Customer>();
  EntityTable<Invoice> get invoices => table<Invoice>();
  EntityTable<Car> get cars => table<Car>();
  EntityTable<Passenger> get passengers => table<Passenger>();
  EntityTable<Country> get countries => table<Country>();
  EntityTable<City> get cities => table<City>();
  EntityTable<License> get licenses => table<License>();
  EntityTable<Article> get articles => table<Article>();
  EntityTable<Remark> get remarks => table<Remark>();

  Box<String, Address> get addresses => box<String, Address>('addresses');
  Box<String, Person> get personCache => box<String, Person>('person_cache');
  Box<String, dynamic> get settings => box<String, dynamic>('settings');
  Box<int, Sketch> get sketches => box<int, Sketch>('sketches');
  SingleBox<Preferences> get preferences => singleBox<Preferences>('preferences');
  SingleBox<Address> get home => singleBox<Address>('home');

  @override
  void configure(Indexes ix) {
    ix.unique<Person>((x) => x.email);
    ix.index<Person>((x) => x.age);
    ix.index<Person>((x) => x.role);
    ix.index<Person>((x) => x.tags);
    ix.rename<Person>((x) => x.nickname, from: 'nick_name');
    ix.unique<User>((x) => x.email);
    ix.index<User>((x) => x.age);
    ix.index<User>((x) => x.tags);
    ix.index<Invoice>((x) => x.total);
    ix.index<Audited>((x) => x.createdAt);
    ix.ignore<Audited>((x) => x.editedBy);
    ix.ignore<Article>((x) => x.draft);
    ix.ignore<Sketch>((x) => x.cursor);
  }

  @override
  FutureOr<void> onUpgrade(int fromVersion, int toVersion) => upgrade?.call(this, fromVersion, toVersion);

  @override
  DataXSchemas get schemas => _schemas;
}
