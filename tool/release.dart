// Release tool for data_x. Run from the repository root:
//
//   dart run tool/release.dart version <x.y.z>     set the version everywhere
//   dart run tool/release.dart bindings            regenerate data_x.h and the Dart bindings
//   dart run tool/release.dart build [targets]     build prebuilt engines + checksums.json
//   dart run tool/release.dart changelog <x.y.z>   add a CHANGELOG section from git history
//   dart run tool/release.dart check               fmt, clippy, cargo test, analyze, tests
//   dart run tool/release.dart release <x.y.z>     all of the above, then commit and tag
//
// `build` without targets builds what this host can: Apple + Android on macOS,
// Linux + Android on Linux, Windows + Android on Windows. Run it on each host
// for the same version; checksums.json is merged. Targets are folder names
// (`macos-arm64`, `ios-arm64-sim`, ...) or `all`.
//
// Flags: --dry-run (print, change nothing), --no-tag (release: skip commit+tag).
// Nothing is ever pushed.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../packages/data_x_core/hook/native_targets.dart';

final _root = Directory.fromUri(Platform.script.resolve('..')).absolute.path.replaceFirst(RegExp(r'[/\\]$'), '');
String _p(String relative) => '$_root/$relative';

const _packages = ['data_x_core', 'data_x_generator', 'data_x_flutter'];
const _usage = 'usage: dart run tool/release.dart <version|bindings|build|changelog|check|release> [args]';

late final bool _dryRun;

Future<void> main(List<String> args) async {
  _dryRun = args.contains('--dry-run');
  final rest = [for (final a in args) if (!a.startsWith('--')) a];
  if (rest.isEmpty) _fail(_usage);
  final [command, ...params] = rest;
  try {
    switch (command) {
      case 'version':
        await setVersion(_versionArg(params));
      case 'bindings':
        await bindings();
      case 'build':
        await buildEngines(params);
      case 'changelog':
        await changelog(_versionArg(params));
      case 'check':
        await check();
      case 'release':
        await release(_versionArg(params), tag: !args.contains('--no-tag'));
      default:
        _fail(_usage);
    }
  } on _Failure catch (e) {
    stderr.writeln('error: ${e.message}');
    exitCode = 1;
  }
}

// ---------------------------------------------------------------------------
// Commands
// ---------------------------------------------------------------------------

/// Writes [version] into every pubspec, the Cargo workspace (and lock file)
/// and data_x_core's version.dart.
Future<void> setVersion(String version) async {
  for (final pkg in _packages) {
    _rewrite('packages/$pkg/pubspec.yaml', RegExp(r'^version:\s*\S+', multiLine: true), 'version: $version');
  }
  _rewrite(
    'native/Cargo.toml',
    RegExp(r'(\[workspace\.package\][^\[]*?\nversion\s*=\s*)"[^"]*"'),
    null,
    replace: (m) => '${m[1]}"$version"',
  );
  _rewrite(
    'packages/data_x_core/lib/src/version.dart',
    RegExp(r"dataXVersion = '[^']*'"),
    "dataXVersion = '$version'",
  );
  await _run(_cargo(), ['update', '--workspace', '--offline'], cwd: _p('native'), env: cargoPath(_cargo()));
  _log('version set to $version');
}

/// Regenerates the C header (cbindgen) and the Dart bindings (ffigen).
Future<void> bindings() async {
  final cbindgen = _which('cbindgen') ?? _fail('cbindgen not found (cargo install cbindgen)');
  // cbindgen reads the crate from the working directory.
  await _run(cbindgen, [
    '--config',
    'cbindgen.toml',
    '--crate',
    'data_x_ffi',
    '--output',
    '../../include/data_x.h',
  ], cwd: _p('native/crates/data_x_ffi'), env: cargoPath(_cargo()));
  await _run(_dart(), ['run', 'tool/ffigen.dart'], cwd: _p('packages/data_x_core'));
}

/// Builds prebuilt engines into `packages/data_x_core/native/` and records their
/// SHA-256 in `native/checksums.json` for the current version.
Future<void> buildEngines(List<String> names) async {
  final version = _currentVersion();
  final targets = _selectTargets(names);
  if (targets.isEmpty) _fail('no buildable targets selected');
  final android = targets.any((t) => t.os == 'android') ? _androidToolchain() : null;
  final cargo = _cargo();
  final targetDir = _p('native/target');

  final sumsFile = File(_p('packages/data_x_core/native/checksums.json'));
  final previous = sumsFile.existsSync()
      ? jsonDecode(sumsFile.readAsStringSync()) as Map<String, Object?>
      : const <String, Object?>{};
  // A new version starts a fresh set: never mix binaries of two versions.
  final files = <String, Object?>{
    if (previous['version'] == version) ...?(previous['files'] as Map<String, Object?>?),
  };

  final installed = (await _output(_rustup(), ['target', 'list', '--installed'], env: cargoPath(cargo)))
      .split('\n')
      .map((s) => s.trim())
      .toSet();
  for (final t in targets) {
    if (!installed.contains(t.triple)) {
      await _run(_rustup(), ['target', 'add', t.triple], env: cargoPath(cargo));
    }
    _log('building $t (${t.triple})');
    await _run(
      cargo,
      cargoBuildArgs(t, targetDir),
      cwd: _p('native'),
      env: {...cargoEnv(t, android: android), ...cargoPath(cargo)},
    );
    final dest = File(_p('packages/data_x_core/native/${t.prebuilt}'));
    if (_dryRun) continue;
    dest.parent.createSync(recursive: true);
    File(cargoOutput(t, targetDir)).copySync(dest.path);
    files[t.prebuilt] = sha256.convert(dest.readAsBytesSync()).toString();
    _log('  ${t.prebuilt}  ${(dest.lengthSync() / 1024).toStringAsFixed(0)} KiB');
  }
  if (_dryRun) return;
  final sorted = {for (final k in files.keys.toList()..sort()) k: files[k]};
  sumsFile.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert({'version': version, 'files': sorted})}\n');
  _log('wrote ${sumsFile.path.substring(_root.length + 1)} (${sorted.length} binaries)');
}

/// Prepends a `## <version>` section to each package's CHANGELOG with the
/// subjects of the commits since the last tag that touched it.
Future<void> changelog(String version) async {
  final last = await _lastTag();
  final range = last == null ? 'HEAD' : '$last..HEAD';
  for (final pkg in _packages) {
    final paths = ['packages/$pkg', if (pkg == 'data_x_core') 'native'];
    final log = await _output('git', ['log', '--no-merges', '--format=%s', range, '--', ...paths], cwd: _root);
    final entries = [for (final l in log.split('\n')) if (l.trim().isNotEmpty) '- ${l.trim()}'];
    if (entries.isEmpty) entries.add('- Version bump (no changes in this package).');
    final file = File(_p('packages/$pkg/CHANGELOG.md'));
    var existing = file.existsSync() ? file.readAsStringSync() : '';
    if (existing.contains('## $version\n')) {
      _log('${file.path.substring(_root.length + 1)} already has $version');
      continue;
    }
    // Drop the template placeholder of never-released packages.
    if (existing.contains('TODO: Describe initial release.')) existing = '';
    final section = '## $version\n\n${entries.join('\n')}\n';
    _write(file.path, existing.isEmpty ? section : '$section\n$existing');
  }
}

/// Everything that must pass before a release.
Future<void> check() async {
  final cargo = _cargo();
  final env = cargoPath(cargo);
  await _run(cargo, ['fmt', '--all', '--check'], cwd: _p('native'), env: env);
  await _run(cargo, ['clippy', '--all-targets', '--', '-D', 'warnings'], cwd: _p('native'), env: env);
  await _run(cargo, ['test', '--release'], cwd: _p('native'), env: env);
  await _run(_dart(), ['run', 'melos', 'run', 'analyze'], cwd: _root, env: env);
  await _run(_dart(), ['run', 'melos', 'run', 'test'], cwd: _root, env: env);
  final example = _p('packages/data_x_flutter/example');
  await _run(_flutter(), ['analyze', '--fatal-infos'], cwd: example, env: env);
  await _run(_flutter(), ['test'], cwd: example, env: env);
}

/// version → bindings → check → build → changelog → commit → tag.
Future<void> release(String version, {required bool tag}) async {
  if (tag && !_dryRun) {
    final status = await _output('git', ['status', '--porcelain'], cwd: _root);
    if (status.trim().isNotEmpty) _fail('the working tree is not clean; commit or stash first');
    if ((await _output('git', ['tag', '--list', 'v$version'], cwd: _root)).trim().isNotEmpty) {
      _fail('tag v$version already exists');
    }
  }
  await setVersion(version);
  await bindings();
  await check();
  await buildEngines(const []);
  await changelog(version);
  if (!tag) {
    _log('release $version prepared (not committed: --no-tag)');
    return;
  }
  await _run('git', ['add', '-A'], cwd: _root);
  await _run('git', ['commit', '-m', 'Release $version'], cwd: _root);
  await _run('git', ['tag', '-a', 'v$version', '-m', 'data_x $version'], cwd: _root);
  _log('tagged v$version. Push with: git push origin HEAD v$version');
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

final class _Failure implements Exception {
  _Failure(this.message);

  final String message;
}

Never _fail(String message) => throw _Failure(message);

void _log(String message) => stdout.writeln(_dryRun ? '[dry-run] $message' : message);

String _versionArg(List<String> params) {
  if (params.length != 1 || !RegExp(r'^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?$').hasMatch(params.single)) {
    _fail('expected one semantic version like 1.2.3');
  }
  return params.single;
}

String _currentVersion() {
  final versions = {
    for (final pkg in _packages) pubspecVersion(File(_p('packages/$pkg/pubspec.yaml')).readAsStringSync()),
  };
  final cargo = RegExp(
    r'\[workspace\.package\][^\[]*?\nversion\s*=\s*"([^"]*)"',
  ).firstMatch(File(_p('native/Cargo.toml')).readAsStringSync())?[1];
  if (versions.length != 1 || versions.single != cargo) {
    _fail('versions disagree (pubspecs: $versions, Cargo: $cargo); run `version` first');
  }
  return cargo!;
}

List<NativeTarget> _selectTargets(List<String> names) {
  if (names.contains('all')) return nativeTargets;
  if (names.isNotEmpty) {
    return [
      for (final n in names) nativeTargets.where((t) => t.dir == n).firstOrNull ?? _fail('unknown target $n'),
    ];
  }
  final hostOs = Platform.isMacOS
      ? {'macos', 'ios'}
      : Platform.isLinux
      ? {'linux'}
      : {'windows'};
  final android = _androidNdk() != null;
  return [
    for (final t in nativeTargets)
      if (hostOs.contains(t.os) || (android && t.os == 'android')) t,
  ];
}

String? _androidNdk() {
  final env = Platform.environment;
  for (final key in ['ANDROID_NDK_HOME', 'ANDROID_NDK_ROOT']) {
    if (env[key] case final dir? when Directory(dir).existsSync()) return dir;
  }
  for (final key in ['ANDROID_HOME', 'ANDROID_SDK_ROOT']) {
    final ndk = Directory('${env[key]}/ndk');
    if (env[key] == null || !ndk.existsSync()) continue;
    final versions = ndk.listSync().whereType<Directory>().map((d) => d.path).toList()..sort(_compareVersionPaths);
    if (versions.isNotEmpty) return versions.last;
  }
  return null;
}

int _compareVersionPaths(String a, String b) {
  List<int> parts(String p) => [for (final s in p.split('/').last.split('.')) int.tryParse(s) ?? 0];
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return pa.length.compareTo(pb.length);
}

AndroidToolchain _androidToolchain() {
  final ndk = _androidNdk() ?? _fail('Android NDK not found (set ANDROID_NDK_HOME or ANDROID_HOME)');
  final host = Platform.isMacOS
      ? 'darwin-x86_64'
      : Platform.isLinux
      ? 'linux-x86_64'
      : 'windows-x86_64';
  final exe = Platform.isWindows ? '.exe' : '';
  final bin = '$ndk/toolchains/llvm/prebuilt/$host/bin';
  final clang = '$bin/clang$exe';
  if (!File(clang).existsSync()) _fail('no clang in $bin');
  return AndroidToolchain(clang, '$bin/llvm-ar$exe', prebuiltAndroidApi);
}

Future<String?> _lastTag() async {
  final result = await Process.run('git', ['describe', '--tags', '--abbrev=0'], workingDirectory: _root);
  return result.exitCode == 0 ? (result.stdout as String).trim() : null;
}

String _cargo() => findCargo() ?? _fail('cargo not found');
String _rustup() => '${File(_cargo()).parent.path}/rustup${Platform.isWindows ? '.exe' : ''}';
String _dart() => Platform.resolvedExecutable;
String _flutter() => _which('flutter') ?? _fail('flutter not found on PATH');

String? _which(String name) {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'];
  final dirs = [
    ...?env['PATH']?.split(Platform.isWindows ? ';' : ':'),
    File(_cargo()).parent.path,
    // `cargo install` puts tools here even when cargo itself is a Homebrew keg.
    if (env['CARGO_HOME'] case final h?) '$h/bin',
    if (home != null) '$home/.cargo/bin',
  ];
  for (final dir in dirs) {
    for (final ext in Platform.isWindows ? ['.exe', '.bat'] : ['']) {
      if (File('$dir/$name$ext').existsSync()) return '$dir/$name$ext';
    }
  }
  return null;
}

void _rewrite(String relative, RegExp pattern, String? replacement, {String Function(Match m)? replace}) {
  final file = File(_p(relative));
  final text = file.readAsStringSync();
  if (!pattern.hasMatch(text)) _fail('pattern not found in $relative');
  _write(file.path, replace != null ? text.replaceFirstMapped(pattern, replace) : text.replaceFirst(pattern, replacement!));
}

void _write(String path, String content) {
  final rel = path.substring(_root.length + 1);
  if (_dryRun) {
    _log('would write $rel');
    return;
  }
  File(path).writeAsStringSync(content);
  _log('updated $rel');
}

Future<void> _run(String exe, List<String> args, {String? cwd, Map<String, String>? env}) async {
  final shown = '${exe.split('/').last} ${args.join(' ')}';
  if (_dryRun) {
    _log('would run: $shown');
    return;
  }
  stdout.writeln('\$ $shown');
  final p = await Process.start(
    exe,
    args,
    workingDirectory: cwd ?? _root,
    environment: env,
    mode: ProcessStartMode.inheritStdio,
    runInShell: Platform.isWindows,
  );
  final code = await p.exitCode;
  if (code != 0) _fail('`$shown` failed with exit code $code');
}

Future<String> _output(String exe, List<String> args, {String? cwd, Map<String, String>? env}) async {
  final r = await Process.run(exe, args, workingDirectory: cwd ?? _root, environment: env, runInShell: Platform.isWindows);
  if (r.exitCode != 0) _fail('`$exe ${args.join(' ')}` failed: ${r.stderr}');
  return r.stdout as String;
}
