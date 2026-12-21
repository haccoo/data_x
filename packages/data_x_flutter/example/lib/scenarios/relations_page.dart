import 'dart:math';

import 'package:data_x_flutter/data_x_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database.dart';
import '../example_classes/car.dart';
import '../example_classes/passenger.dart';
import 'widgets.dart';

enum _Side { cars, passengers }

/// Relations: nested includes and Entity Framework style back-references.
class const RelationsPage({super.key, required final Database db}) extends StatefulWidget {
  @override
  State<RelationsPage> createState() => _RelationsPageState();
}

class _RelationsPageState extends State<RelationsPage> {
  Database get db => widget.db;

  _Side side = .cars;

  // Which relations the cars query loads.
  bool passengers = true;
  bool country = true;
  bool cities = false;
  bool license = true;

  // The passengers query.
  bool adultsOnly = false;

  List<Car> cars = [];
  List<Passenger> riders = [];
  String elapsed = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _code => switch (side) {
    .cars => _carsCode(),
    .passengers =>
      'db.passengers.query()\n'
          '${adultsOnly ? '    .filter((p) => p.age >= 18)\n' : ''}'
          '    .includeCar()\n'
          '    .get();',
  };

  String _carsCode() {
    if (!passengers) return 'db.cars.query().get();';
    final nested = [
      if (country) cities ? '.includeCountry((c) => c.includeCities())' : '.includeCountry()',
      if (license) '.includeLicense()',
    ];
    final arg = nested.isEmpty ? '' : '(p) => p\n        ${nested.join('\n        ')}';
    return 'db.cars.query()\n    .includePassengers($arg)\n    .get();';
  }

  Query<Car, QStart> _carsQuery() {
    final q = db.cars.query();
    if (!passengers) return q;
    if (!country && !license) return q.includePassengers();
    return q.includePassengers((p) {
      var include = p;
      if (country) include = include.includeCountry(cities ? (c) => c.includeCities() : null);
      if (license) include = include.includeLicense();
      return include;
    });
  }

  Future<void> _load() async {
    final sw = Stopwatch()..start();
    if (side == .cars) {
      final loaded = await _carsQuery().get();
      sw.stop();
      if (!mounted) return;
      setState(() {
        cars = loaded;
        elapsed = ms(sw);
      });
    } else {
      final Query<Passenger, QAfterFilter> q = adultsOnly
          ? db.passengers.query().filter((p) => p.age >= 18)
          : db.passengers.query();
      final loaded = await q.includeCar().get();
      sw.stop();
      if (!mounted) return;
      setState(() {
        riders = loaded;
        elapsed = ms(sw);
      });
    }
  }

  Future<void> _addPassenger() async {
    const names = ['Deniz', 'Lena', 'Sora', 'Emre', 'Noah', 'Aiko', 'Can', 'Lukas'];
    final random = Random();
    final carIds = (await db.cars.query().get()).map((c) => c.id).toList();
    await db.passengers.put(
      Passenger(
        carId: carIds[random.nextInt(carIds.length)],
        name: names[random.nextInt(names.length)],
        age: 5 + random.nextInt(60),
        countryId: 1 + random.nextInt(3),
        licenseId: random.nextBool() ? 1 + random.nextInt(3) : null,
      ),
    );
    await _load();
  }

  Future<void> _delete(Passenger p) async {
    await db.passengers.delete(p.id);
    if (mounted) toast(context, '${p.name} left the car');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Relations & includes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addPassenger,
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Passenger'),
      ),
      body: ListView(
        padding: const .fromLTRB(16, 8, 16, 96),
        children: [
          const Explainer(
            'Relation fields are not stored: a query loads them with includeX(), one batch per level. '
            'Inside one result every record is a single object, and relations point back at it: '
            'a passenger loaded through its car has passenger.car == that very car.',
          ),
          const SizedBox(height: 12),
          SegmentedButton<_Side>(
            segments: const [
              ButtonSegment(value: .cars, label: Text('From cars'), icon: Icon(Icons.directions_car_outlined)),
              ButtonSegment(value: .passengers, label: Text('From passengers'), icon: Icon(Icons.person_outline)),
            ],
            selected: {side},
            onSelectionChanged: (s) {
              setState(() => side = s.single);
              _load();
            },
          ),
          const SizedBox(height: 12),
          if (side == .cars) _carOptions() else _passengerOptions(),
          const SizedBox(height: 12),
          CodeBlock(_code, caption: 'QUERY'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              StatChip('time', elapsed),
              StatChip('results', '${side == .cars ? cars.length : riders.length}'),
            ],
          ),
          const SizedBox(height: 8),
          if (side == .cars)
            for (final car in cars) _CarCard(car, showPassengers: passengers, onDelete: _delete)
          else
            for (final p in riders) _RiderTile(p),
        ],
      ),
    );
  }

  Widget _chip(String label, bool value, ValueChanged<bool>? onChanged) => FilterChip(
    label: Text(label),
    selected: value,
    onSelected: onChanged == null
        ? null
        : (v) {
            onChanged(v);
            _load();
          },
  );

  Widget _carOptions() => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      _chip('passengers', passengers, (v) => setState(() => passengers = v)),
      _chip('› country', country, passengers ? (v) => setState(() => country = v) : null),
      _chip('› country › cities', cities, passengers && country ? (v) => setState(() => cities = v) : null),
      _chip('› license', license, passengers ? (v) => setState(() => license = v) : null),
    ],
  );

  Widget _passengerOptions() => Column(
    crossAxisAlignment: .start,
    children: [
      _chip('adults only (filter)', adultsOnly, (v) => setState(() => adultsOnly = v)),
      const SizedBox(height: 8),
      const Explainer(
        'includeCar() also fills car.passengers, with the passengers of this result only '
        '(as Entity Framework does). Filter out the children and watch the lists shrink. '
        'For the complete list ask for it: includeCar((c) => c.includePassengers()).',
        icon: Icons.info_outline,
      ),
    ],
  );
}

class const _CarCard(
  final Car car, {
  required final bool showPassengers,
  required final ValueChanged<Passenger> onDelete,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const .symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          ListTile(
            leading: CircleAvatar(child: Text('${car.id}')),
            title: Text(car.name, style: const TextStyle(fontWeight: .w600)),
            subtitle: Text(car.model),
            trailing: showPassengers ? Text('${car.passengers.length} 👤') : null,
          ),
          if (showPassengers && car.passengers.isEmpty)
            Padding(
              padding: const .fromLTRB(16, 0, 16, 16),
              child: Text('No passengers', style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
          for (final p in car.passengers)
            Dismissible(
              key: ValueKey(('passenger', p.id)),
              direction: .endToStart,
              background: Container(
                color: scheme.errorContainer,
                alignment: .centerRight,
                padding: const .only(right: 24),
                child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
              ),
              onDismissed: (_) => onDelete(p),
              child: ListTile(
                dense: true,
                contentPadding: const .only(left: 32, right: 16),
                leading: Text(p.country?.flag ?? '·', style: const TextStyle(fontSize: 20)),
                title: Text('${p.name}, ${p.age}'),
                subtitle: Text(
                  [
                    if (p.country != null) p.country!.name,
                    if (p.country?.cities.isNotEmpty ?? false) p.country!.cities.map((c) => c.name).join(', '),
                    if (p.license != null) 'license ${p.license!.code}',
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  builder: (_) => _PassengerSheet(p, owner: car),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Walks from a passenger back to its car and around again.
class const _PassengerSheet(final Passenger p, {required final Car owner}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final car = p.car!;
    final same = identical(car, owner);
    return Padding(
      padding: const .fromLTRB(16, 0, 16, 32),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: [
          Text(p.name, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          CodeBlock(
            'passenger.car!.name\n'
            '  → ${car.name}\n'
            'identical(passenger.car, car)\n'
            '  → $same\n'
            'passenger.car!.passengers\n'
            '  → ${car.passengers.map((x) => x.name).join(', ')}\n'
            'passenger.car!.passengers[0].car!.name\n'
            '  → ${car.passengers.first.car!.name}',
            caption: 'NAVIGATION',
          ),
          const SizedBox(height: 12),
          Explainer(
            same
                ? 'No extra query ran: passenger.car is the car object that loaded this passenger, '
                      'so navigation can go round and round.'
                : 'passenger.car is a different object.',
            icon: same ? Icons.check_circle_outline : Icons.error_outline,
          ),
        ],
      ),
    );
  }
}

class const _RiderTile(final Passenger p) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final car = p.car;
    return Card(
      margin: const .symmetric(vertical: 4),
      child: ListTile(
        title: Text('${p.name}, ${p.age}'),
        subtitle: Text(
          car == null ? 'no car' : '${car.name} · car.passengers: ${car.passengers.map((x) => x.name).join(', ')}',
        ),
        leading: const Icon(Icons.person_outline),
      ),
    );
  }
}
