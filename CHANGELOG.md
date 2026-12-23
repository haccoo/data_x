<p align="center">
  <img src="https://raw.githubusercontent.com/haccoo/data_x/main/assets/brand/mark.svg" alt="data_x" width="96">
</p>

# Changelog

All notable changes to data_x. The Dart packages and the Rust engine share one version.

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
