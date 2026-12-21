// Build hook: provides the data_x engine (`package:data_x_core/data_x`) as a code asset.
//
// - In a repository checkout (Rust sources at `../../native`) the engine is compiled
//   with cargo, so a stale binary never hides a source change. Needs a Rust toolchain
//   with the target installed (`rustup target add <triple>`).
// - Without the sources (the published package) the prebuilt binary in
//   `native/<os>-<arch>[-sim]/` is used. It must match the SHA-256 and the package
//   version in `native/checksums.json`, both written by tool/release.dart.
//
// User defines (pubspec `hooks: user_defines: data_x_core: ...`):
//   prebuilt: true | false    force the prebuilt binary (true) or a source build (false)
//   cargo: /path/to/cargo     cargo executable when it is not on PATH or in a standard place

import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:hooks/hooks.dart';

import 'package:data_x_core/src/native_targets.dart';

const _assetName = 'data_x';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final target = _targetOf(code);
    final workspace = input.packageRoot.resolve('../../native/');
    final hasSources = File.fromUri(workspace.resolve('Cargo.toml')).existsSync();

    final usePrebuilt = switch (input.userDefines['prebuilt']) {
      final bool forced => forced,
      _ => !hasSources,
    };
    final Uri file;
    if (usePrebuilt) {
      file = _verifiedPrebuilt(input.packageRoot, target, output);
    } else if (hasSources) {
      file = await _cargoBuild(input, output, target, workspace);
    } else {
      throw StateError('`prebuilt: false` needs the Rust sources at ${workspace.toFilePath()}.');
    }

    output.assets.code.add(
      CodeAsset(package: input.packageName, name: _assetName, linkMode: DynamicLoadingBundled(), file: file),
    );
  });
}

NativeTarget _targetOf(CodeConfig code) {
  final os = code.targetOS;
  final arch = code.targetArchitecture;
  final sim = os == OS.iOS && code.iOS.targetSdk == IOSSdk.iPhoneSimulator;
  return findTarget(os.name, arch.name, simulator: sim) ??
      (throw UnsupportedError('data_x does not support $os-$arch${sim ? ' (simulator)' : ''}'));
}

Uri _verifiedPrebuilt(Uri root, NativeTarget target, BuildOutputBuilder output) {
  final lib = File.fromUri(root.resolve('native/${target.prebuilt}'));
  final sums = File.fromUri(root.resolve('native/checksums.json'));
  final pubspec = File.fromUri(root.resolve('pubspec.yaml'));
  if (!lib.existsSync() || !sums.existsSync()) {
    throw StateError(
      'data_x ships no prebuilt engine for ${target.dir}. '
      'Build from a repository checkout with Rust installed instead.',
    );
  }
  output.dependencies.addAll([lib.uri, sums.uri, pubspec.uri]);
  final json = jsonDecode(sums.readAsStringSync()) as Map<String, Object?>;
  final version = pubspecVersion(pubspec.readAsStringSync());
  if (json['version'] != version) {
    throw StateError('Prebuilt engines are for data_x ${json['version']}, but data_x_core is $version.');
  }
  final expected = (json['files'] as Map<String, Object?>?)?[target.prebuilt];
  final actual = sha256.convert(lib.readAsBytesSync()).toString();
  if (expected != actual) {
    throw StateError(
      'Checksum mismatch for prebuilt ${target.prebuilt} (expected $expected, got $actual). '
      'Refusing to bundle it.',
    );
  }
  return lib.uri;
}

Future<Uri> _cargoBuild(BuildInput input, BuildOutputBuilder output, NativeTarget target, Uri workspace) async {
  output.dependencies.addAll([workspace.resolve('Cargo.toml'), workspace.resolve('Cargo.lock')]);
  for (final dir in ['crates/data_x_engine', 'crates/data_x_ffi']) {
    for (final e in Directory.fromUri(workspace.resolve('$dir/')).listSync(recursive: true)) {
      if (e is File && (e.path.endsWith('.rs') || e.path.endsWith('Cargo.toml'))) output.dependencies.add(e.uri);
    }
  }

  final code = input.config.code;
  final cc = code.targetOS == OS.android ? code.cCompiler : null;
  final cargo =
      findCargo(input.userDefines['cargo'] as String?) ??
      (throw StateError(
        'cargo not found. Install Rust (https://rustup.rs) or set the user define '
        '`hooks: user_defines: data_x_core: cargo: <path>` in your pubspec.',
      ));
  final targetDir = input.outputDirectoryShared.resolve('cargo/').toFilePath();
  final env = {
    ...cargoEnv(
      target,
      appleVersion: switch (code.targetOS) {
        OS.macOS => _appleVersion(code.macOS.deploymentVersion),
        OS.iOS => _appleVersion(code.iOS.deploymentVersion),
        _ => null,
      },
      android: cc == null
          ? null
          : AndroidToolchain(cc.compiler.toFilePath(), cc.archiver.toFilePath(), code.android.targetNdkApi),
    ),
    ...cargoPath(cargo),
  };
  final result = await Process.run(
    cargo,
    cargoBuildArgs(target, targetDir),
    workingDirectory: workspace.toFilePath(),
    environment: env,
    runInShell: Platform.isWindows,
  );
  if (result.exitCode != 0) {
    throw ProcessException(
      'cargo',
      ['build', '--target', target.triple],
      'Building the data_x engine failed. Is Rust installed with `rustup target add ${target.triple}`?\n'
          '${result.stderr}',
      result.exitCode,
    );
  }
  final out = File.fromUri(input.outputDirectory.resolve(target.libFile));
  File(cargoOutput(target, targetDir)).copySync(out.path);
  return out.uri;
}

String _appleVersion(AppleVersion v) => '${v.major}.${v.minor}';
