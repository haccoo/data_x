<p align="center">
  <img src="https://raw.githubusercontent.com/hakanberkbalcilar/data_x/main/assets/brand/mark.svg" alt="data_x" width="96">
</p>

# Changelog

All notable changes to data_x. The Dart packages and the Rust engine share one version.

## Unreleased

The first release.

### Engine

- Rust storage engine: 16 KiB pages, B+Trees with order-preserving byte keys, overflow pages for large values, a freelist.
- Write-ahead log with chained checksums, crash recovery, and a background checkpoint thread that never stops readers or the writer.
- One writer with group commit and any number of snapshot readers.
- Durability modes `normal` (the default: synced at checkpoints, never corrupt) and `full` (every commit synced).
- Optional AES-256-GCM encryption per page, with a raw key or an Argon2id passphrase. It covers keys, indexes and metadata.
- `compact()` shrinks the file to the data in use.

### Dart (`data_x_core`, `data_x_generator`)

- Tables: entities without annotations, `int` or `String` ids, indexes, type-safe staged queries, `watch()`, schema reconciliation and `onUpgrade` migrations.
- Nested includes in the style of Entity Framework: one batch per level, one instance per record, back-references and fix-up.
- Boxes: `int` or `String` keys, typed or dynamic values, ordered range reads, `watch()` and `watchKey()`.
- Transactions with `write()` / `writeSync()` that roll back on any exception.
- An object cache shared between reads for immutable entities.
- One `encryption:` parameter on the context says where the key comes from: `.managed` (created and stored by data_x_flutter), `.key(() => ...)` (your own key, asked on every open) or none.
- `ix.ignore<T>((x) => x.field)` keeps a field out of storage; it reads back as its constructor default.
- `configure` declarations on a base class (`ix.index<BaseEntity>((x) => x.createdAt)`) apply to every table and stored class that extends or implements it.
- A code generator that writes codecs, schemas, `copyWith`, queries, includes and typed deletes.

### Flutter (`data_x_flutter`)

- App directories and encryption keys kept in the Keychain, the Android Keystore, libsecret or DPAPI.
- iOS file protection, backup exclusion, and lifecycle handling (checkpoint in the background, release memory under pressure).
- Swift Package Manager on iOS and macOS; Android uses the Flutter template defaults.

### Tooling and docs

- Release tool: versions, bindings, prebuilt engines with checksums, changelog, checks, tag.
- Benchmark against Hive CE and ObjectBox, and a scenario example app.
- README with benchmarks, and the data_x logo.
