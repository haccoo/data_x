<p align="center">
  <img src="https://raw.githubusercontent.com/haccoo/data_x/main/assets/brand/mark.svg" alt="data_x" width="96">
</p>

# Changelog

All notable changes to data_x. The Dart packages and the Rust engine share one version.

## 0.6.0 - 2027-01-02

### Engine

- Damage inside the write-ahead log no longer drops the commits after it silently. Usually nothing is lost now; otherwise the last state before the damage is opened and a copy of the files is kept (see `onWalRecovery` below).
- A power loss during a checkpoint could mix pages of different commits when the newest ones had not reached the disk yet. The write-ahead log is now synced first.
- `open()` notices a file that lost its end and reports it as damaged, so `onCorruption` is called. Before, only reading the missing records failed.
- An open that fails leaves the files exactly as they were.
- Opening a database right after closing it no longer fails as locked when the app starts another process at that moment.

### Dart

- **Breaking:** `db.dataX` is now `db.maintenance`, with only what looks after the file: `stats()`, `compact()`, `checkpoint()`, `checkIntegrity()`, `releaseMemory()` and `path`.
- **Breaking:** the `DataX` class is internal now, and with it `DataX.open`, `DataXChange` and the stream `changes`. A class that extends `DataXContext` is the one way to open a database; for changes, use `watch()` of a query or box.
- Override `onWalRecovery(report)` in your database class to learn that the write-ahead log was damaged: how many commits are lost at least (0 when everything was recovered) and where the copy of the files is.
- `checkpoint(wait: false)` never waits for a running write, and the checkpoint is made up for once the write, or a reader in another isolate, is done.
- `damagedFiles()` keeps the order by age with ten or more files of the same second.

### Flutter

- **Breaking:** `DataXFlutter` only has `useTestStorage()`. Instead of `DataXFlutter.open` and `.delete`, use `open()` and `deleteDatabase()` of your `DataXContext`. `DataXLifecycle` is internal (`manageLifecycle:` stays).
- The checkpoint when the app goes to the background is no longer skipped for good when a write is running at that moment.
- `deleteDatabase()` throws a `KeyUnavailableException` instead of a `PlatformException` when the secure storage cannot be used, and then deletes nothing. Before, the files were gone and the key stayed.

## 0.5.0 - 2026-12-29

### Engine

- `checkpoint()` empties the WAL file instead of keeping its size, and with it the checkpoint when a Flutter app goes to the background. A small database next to a WAL of 20 MB could exceed the 25 MB that Android backs up.
- The WAL no longer grows without bound while many small writes follow each other without a pause.
- `repair()` finds records whose page is fine but whose way there is damaged: only what is on damaged pages is lost.
- The list of tables has a copy, so `repair()` also works when that page is damaged. It is written with the first change after the update. Files stay compatible with 0.4.0 in both directions.

### Dart

- `damagedFiles()` and `deleteDamagedFiles()` for the damaged files kept by `repair()`, `restoreFrom()` and `onCorruption`.

### Flutter

- `KeyUnavailableException` instead of a `PlatformException` when the key of an `encryption: .managed` database cannot be read right now; `KeyLostException` still means that it is gone.
- `DataXFlutter.useTestStorage(directory)` for unit tests of databases that need the platform (default directories, `encryption: .managed`).
- `open()` works in unit tests without `TestWidgetsFlutterBinding.ensureInitialized()`.

### Tooling and docs

- New benchmark results in the README, now the median of 21 runs instead of a single one.

## 0.4.0 - 2026-12-26

### Engine
- Backup, restore and repair of database files (see Dart).
- After a failed disk sync, later writes say so instead of reporting a corrupted file; reopening the database clears it.
- A disk error while opening is reported as such. Before, it could be taken for a file that is not a database, or for the end of the write-ahead log.

### Dart
- `db.backupTo(path)` writes a checked copy of the database to one file while it is in use, and `db.restoreFrom(path)` replaces everything with it. A backup that cannot be used leaves the current data as it is.
- Override `onCorruption` in your database class to decide what happens when `open()` finds a damaged file: look at it, `repair()` it, restore a backup or start empty. By default `open()` throws, as before. The damaged file is always kept.
- `db.repair()` saves every readable record of a database that turns out to be damaged later, and reports what was lost.
- Databases with a passphrase open again. Since 0.2.1, `open()` of a `DataXContext` with `.key(() => .passphrase(...))` failed with "Illegal argument in isolate message".
- A write whose disk sync failed is announced to `watch` streams: the data is there, only not safe from a power loss yet. The write still throws.
- A database with only simple boxes, such as `SingleBox<String>`, generates; before, the build failed with "declares no tables or boxes".

### Flutter
- Android and Windows: a stored key that is damaged or can no longer be unwrapped gives a `KeyLostException`; before, it was a general platform error. Reading a key on Android never creates a new master key.
- `deleteDatabase()` also deletes damaged files that were kept.

### Tooling and docs
- The usage part of the README is rewritten in smaller steps, with examples for `SingleBox<String>`, boxes of your own classes, deleting with a query, backups and damaged files.

## 0.3.0 - 2026-12-24

### Dart
- `db.cars.update(id, (car) => car.copyWith(...))` changes the stored record in one transaction, so changes made at the same time are all kept. Returns the new record, or null when there is none. Run `build_runner` again to get it.
- `db.cars.query().watchById(id)` watches one record and emits null when it is deleted. Run `build_runner` again to get it.
- `db.cars.putIfAbsent(car)` stores a record only when its id is not taken, and returns whether it did.
- `db.write(..., durability: .full)` puts one important write, and all earlier ones, on disk before it returns, in a database that otherwise uses the faster `.normal`.
- `DataX.changes` names the ids of records that got their id on insert; before, such an insert was reported as a change of the whole table.

### Tooling and docs
- The example app shows one product live and sells it with `update`.

## 0.2.1 - 2026-12-24

### Dart
- `open()` may be called from several places: calls at the same time share one opening, and on an open database it does nothing. Before, two calls at the same time left a connection open that `close()` did not close; after deleting and reopening such a database, old records came back and new ones could be lost.
- `close()` waits for an `open()` that is still running. Before, the database stayed open.
- `close()` inside a write transaction or `onUpgrade` throws a `StateError`.

### Flutter
- `deleteDatabase()` touches the key storage only with `encryption: .managed`. Databases with a `directory` and without a managed key now open and delete without platform code, so plain unit tests can do both.
- `deleteDatabase()` deletes the files in the directory given to `open(directory: ...)`. Before, it looked only in the constructor's or the default directory and left them there.
- The file protection of iOS and the backup flag of Apple platforms are no longer requested on other platforms on every open.

## 0.2.0 - 2026-12-23

### Engine
- A write-ahead log written by another engine version is refused with an error instead of being discarded silently.

### Dart
- `SingleBox<Settings>` stores one object without a key: `get`, `put`, `update`, `delete`, `watch` and `watchField((s) => s.darkMode)`, which only reports changes of that field. The README and the example app keep their settings in one.
- Index changes, `onUpgrade` and storing the new version are one transaction: a migration that fails keeps nothing and runs again on the next open. `compact()` and `checkpoint()` cannot be called inside it.
- A new unique index no longer keeps a database with duplicates from opening: `onUpgrade` runs first and can remove them.
- Opening a database written by a newer version throws the new `UnsupportedVersionException` instead of a `StateError`.
- In debug mode, opening a table whose stored records no longer fit the entity class (a new required field without a default, a rename without `ix.rename`, a changed type) prints a warning that names the fix. Run `build_runner` again to turn it on.
- `IntegrityReport`, `CompactionReport` and `DataXStats` print their values.

### Flutter
- When the stored key of a `.managed` database is gone, `open` throws the new `KeyLostException` and no longer stores a new key that cannot open the file.

### Tooling and docs
- The README says what runs on the UI thread, that missing fields of old records read as the constructor default, and how to use a database in unit tests.
- The README's examples build on one `Car` table, come in the order you need them, and show what adding a field does to records saved before.

## 0.1.5 - 2026-12-23

### Engine
- Prebuilt engines ship for Linux and Windows too (x64 and arm64), so apps build there without Rust.

### Tooling and docs
- The packages link to their source and issue tracker on GitHub, which moved to `haccoo/data_x`, and list their topics on pub.dev.
- `SECURITY.md` explains how to report a vulnerability privately.
- The README says plainly that the Android engine supports devices with 16 KB memory pages.
- The README names the Dart version the packages need: 3.14.0 or later.
- Every change is tested on Linux and Windows with GitHub Actions, which also build the Linux and Windows engines.

## 0.1.4 - 2026-12-23

### Flutter
- Stored encryption keys now use names under `dev.haccoo.datax` in the Android Keystore, the Apple Keychain and libsecret. Databases encrypted by earlier versions on Android, iOS and macOS still open.

### Tooling and docs
- The README shows the benchmark results as charts; the exact numbers are in a fold-out below them.
- The README's feature list has icons.
- data_x now calls itself a NoSQL database everywhere.

## 0.1.3 - 2026-12-21

### Tooling and docs
- Each package page on pub.dev shows only what concerns that package, and the install instructions are current.
- The Example tab of every package shows a short todo example.

## 0.1.1 - 2026-12-21

### Flutter
- First release of `data_x_flutter` on pub.dev; it now depends on the published `data_x_core`.
- `backup:` is replaced by `excludeFromBackup:` (default false). Databases with a managed key are always kept out of device backups, because their key cannot be restored.

### Tooling and docs
- The package pages on pub.dev now show the full project README, with links and images that work there.
- `data_x_core` and `data_x_generator` have examples; code is formatted at a page width of 120.

## 0.1.0 - 2026-12-21

**First beta release.** See the [README](https://github.com/haccoo/data_x#readme) for what data_x does. The public API may still change before 1.0.
