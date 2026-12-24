import 'dart:io';

import 'package:data_x_flutter_example/database/database.dart';
import 'package:data_x_flutter_example/database/seed.dart';
import 'package:data_x_flutter_example/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory dir;
  late Database db;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dx_example');
    // openSync uses the given directory directly (no platform channel in tests).
    db = Database(dir.path)..openSync();
  });

  tearDown(() async {
    await db.close(); // a no-op when the test closed it already
    dir.deleteSync(recursive: true);
  });

  /// Lets real async work (native callbacks, isolates) finish, then settles frames.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
  }

  /// Disposes the widgets (and their watch streams), then closes the database
  /// on the real event loop: writes started by taps completed in the test's
  /// fake-async zone, whose callbacks a plain tearDown would never run.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(db.close);
  }

  /// A code block line (a Text) that contains [text].
  Finder code(String text) => find.byWidgetPredicate((w) => w is Text && (w.data?.contains(text) ?? false));

  Future<void> openScenario(WidgetTester tester, Scenario s) async {
    // A tall phone-sized screen, so most of a scenario is laid out at once.
    tester.view
      ..physicalSize = const Size(1200, 3000)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(db.resetDemoData);
    await tester.pumpWidget(ExampleApp(db: db));
    await settle(tester);
    await tester.ensureVisible(find.byKey(ValueKey(s)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey(s)));
    await settle(tester);
  }

  testWidgets('home lists every scenario', (tester) async {
    await tester.runAsync(db.resetDemoData);
    await tester.pumpWidget(ExampleApp(db: db));
    await settle(tester);
    for (final s in Scenario.values) {
      await tester.scrollUntilVisible(find.text(s.title), 100);
      expect(find.text(s.title), findsOneWidget);
    }
    await finish(tester);
  });

  testWidgets('relations: nested includes and the back-reference', (tester) async {
    await openScenario(tester, .relations);
    expect(find.text('Red Falcon'), findsOneWidget);
    expect(find.text('Hakan, 26'), findsOneWidget);
    expect(find.textContaining('Türkiye'), findsWidgets);
    await tester.tap(find.text('Hakan, 26'));
    await settle(tester);
    expect(code('identical(passenger.car, car)\n  → true'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('queries: index condition, filter and count', (tester) async {
    await openScenario(tester, .queries);
    expect(code('.categoryEqualTo(.laptop)'), findsOneWidget);
    final laptops = await tester.runAsync(() => db.products.query().categoryEqualTo(.laptop).count());
    expect(find.text('count()  $laptops', findRichText: true), findsOneWidget);
    await tester.tap(find.text('in stock'));
    await settle(tester);
    expect(code('.filter((p) => p.stock > 0)'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('queries: a product is watched and sold by id', (tester) async {
    await openScenario(tester, .queries);
    final laptops = (await tester.runAsync(() => db.products.query().categoryEqualTo(.laptop).get()))!;
    final p = (laptops.where((p) => p.stock > 1).toList()..sort((a, b) => a.price.compareTo(b.price))).first;
    await tester.scrollUntilVisible(find.text(p.name), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(p.name));
    await settle(tester);
    await tester.tap(find.text('Sell one'));
    await settle(tester);
    // The sheet follows the record; the list below it is read again on close.
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('${p.stock - 1} in stock')), findsOneWidget);
    expect(db.products.query().getByIdSync(p.id)!.stock, p.stock - 1);
    await finish(tester);
  });

  testWidgets('box: settings are one object, watched by field', (tester) async {
    await openScenario(tester, .box);
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await settle(tester);
    }

    ThemeMode? theme() => tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode;

    expect(code("Settings(userName: 'Hakan', darkMode: false"), findsOneWidget);
    expect(theme(), ThemeMode.light);
    await tester.enterText(find.byType(TextFormField), 'Ada');
    await tester.testTextInput.receiveAction(.done);
    await settle(tester);
    expect(code("Settings(userName: 'Ada', darkMode: false"), findsOneWidget);
    expect(code('fired 0 times'), findsOneWidget, reason: 'darkMode did not change');

    await tap(find.text('darkMode'));
    expect(db.settings.getSync()!.darkMode, isTrue);
    expect(code("Settings(userName: 'Ada', darkMode: true"), findsOneWidget);
    expect(code('fired 1 times'), findsOneWidget);
    expect(theme(), ThemeMode.dark);

    await tap(find.text('Back to defaults'));
    expect(db.settings.getSync(), isNull);
    expect(code('nothing stored'), findsOneWidget);
    expect(theme(), ThemeMode.light);
    await finish(tester);
  });

  testWidgets('box: cached values are listed by key', (tester) async {
    await openScenario(tester, .box);
    expect(code("'cars/2': {name: Blue Whale, price: 31000}"), findsOneWidget);
    await tester.ensureVisible(find.text('Cache a car'));
    await tester.tap(find.text('Cache a car'));
    await settle(tester);
    expect(db.cache.getSync('cars/3'), {'name': 'Car 3', 'price': 22000});
    expect(code("'cars/3': {name: Car 3"), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await settle(tester);
    expect(db.cache.lengthSync, 0);
    expect(code('(empty)'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('transactions: a crash rolls back, a transfer keeps the total', (tester) async {
    await openScenario(tester, .transactions);
    expect(find.text('Total €1750.00'), findsOneWidget);
    await tester.tap(find.text('Crash after the debit'));
    await tester.pump();
    await tester.ensureVisible(find.text('Transfer').last);
    await tester.tap(find.text('Transfer').last);
    await settle(tester);
    expect(find.textContaining('Rolled back'), findsOneWidget);
    expect(db.accounts.query().getByIdSync(1)!.balance, 100000);
    await tester.tap(find.text('Crash after the debit'));
    await tester.pump();
    await tester.tap(find.text('Transfer').last);
    await settle(tester);
    expect(find.textContaining('Committed'), findsOneWidget);
    expect(db.accounts.query().getByIdSync(1)!.balance, 90000);
    expect(db.accounts.query().getByIdSync(2)!.balance, 60000);
    await tester.ensureVisible(find.text('1 transfers'));
    expect(find.text('1 transfers'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('maintenance: write, delete half, compact', (tester) async {
    await openScenario(tester, .maintenance);
    for (final label in ['Write 5 MB', 'Delete half', 'Compact']) {
      await tester.tap(find.text(label));
      await tester.pump();
      // The progress bar animates while the action runs on the real event loop.
      for (var i = 0; i < 100 && find.byType(LinearProgressIndicator).evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Compact · '), findsOneWidget);
    expect(find.textContaining(RegExp(r'^pages \d+ → \d+ · on disk')), findsOneWidget);
    expect(db.scratch.lengthSync, 2500);
    await finish(tester);
  });
}
