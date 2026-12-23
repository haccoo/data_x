// Release tool for data_x. Run from the repository root:
//
//   dart run tool/release.dart version <x.y.z>     set the version everywhere
//   dart run tool/release.dart bindings            regenerate data_x.h and the Dart bindings
//   dart run tool/release.dart build [targets]     build prebuilt engines + checksums.json
//   dart run tool/release.dart import <folder>     take over engines built by the Engines workflow
//   dart run tool/release.dart changelog <x.y.z>   date the Unreleased CHANGELOG section, copy it to the packages
//   dart run tool/release.dart readme              write each package's README from README.md, for pub.dev
//   dart run tool/release.dart check               fmt, clippy, cargo test, analyze, tests
//   dart run tool/release.dart release <x.y.z>     all of the above, then commit and tag
//
// `build` without targets builds what this host can: Apple + Android on macOS,
// Linux + Android on Linux, Windows + Android on Windows. Run it on each host
// for the same version (or `import` what GitHub Actions built); checksums.json
// is merged. Targets are folder names
// (`macos-arm64`, `ios-arm64-sim`, ...) or `all`.
//
// Flags: --dry-run (print, change nothing), --no-tag (release: skip commit+tag).
// Nothing is ever pushed.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

// By path, not `package:data_x_core/...`: depending on data_x_core would run its
// build hook (an engine build) every time this tool starts.
// ignore: avoid_relative_lib_imports
import '../packages/data_x_core/lib/src/native_targets.dart';

final _root = Directory.fromUri(Platform.script.resolve('..')).absolute.path.replaceFirst(RegExp(r'[/\\]$'), '');
String _p(String relative) => '$_root/$relative';

const _packages = ['data_x_core', 'data_x_generator', 'data_x_flutter'];
const _usage =
    'usage: dart run tool/release.dart <version|bindings|build|import|changelog|readme|check|release> [args]';

late final bool _dryRun;

Future<void> main(List<String> args) async {
  _dryRun = args.contains('--dry-run');
  final rest = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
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
      case 'import':
        if (params.length != 1) _fail('expected the folder with the unzipped engines');
        importEngines(params.single);
      case 'changelog':
        await changelog(_versionArg(params));
      case 'readme':
        readme();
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

/// Writes [version] into every pubspec (data_x_flutter's data_x_core constraint
/// included), the Cargo workspace (and lock file) and data_x_core's version.dart.
Future<void> setVersion(String version) async {
  for (final pkg in _packages) {
    _rewrite('packages/$pkg/pubspec.yaml', RegExp(r'^version:\s*\S+', multiLine: true), 'version: $version');
  }
  // In 0.x, ^0.1.5 excludes 0.2.0: without this the plugin would get an old core.
  _rewrite(
    'packages/data_x_flutter/pubspec.yaml',
    RegExp(r'^  data_x_core:\s*\^\S+', multiLine: true),
    '  data_x_core: ^$version',
  );
  _rewrite(
    'native/Cargo.toml',
    RegExp(r'(\[workspace\.package\][^\[]*?\nversion\s*=\s*)"[^"]*"'),
    null,
    replace: (m) => '${m[1]}"$version"',
  );
  _rewrite('packages/data_x_core/lib/src/version.dart', RegExp(r"dataXVersion = '[^']*'"), "dataXVersion = '$version'");
  await _run(_cargo(), ['update', '--workspace', '--offline'], cwd: _p('native'), env: cargoPath(_cargo()));
  _log('version set to $version');
}

/// Regenerates the C header (cbindgen) and the Dart bindings (ffigen).
Future<void> bindings() async {
  final cbindgen = _which('cbindgen') ?? _fail('cbindgen not found (cargo install cbindgen)');
  // cbindgen reads the crate from the working directory.
  await _run(
    cbindgen,
    ['--config', 'cbindgen.toml', '--crate', 'data_x_ffi', '--output', '../../include/data_x.h'],
    cwd: _p('native/crates/data_x_ffi'),
    env: cargoPath(_cargo()),
  );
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

  final files = _checksums(version);

  final installed = (await _output(_rustup(), [
    'target',
    'list',
    '--installed',
  ], env: cargoPath(cargo))).split('\n').map((s) => s.trim()).toSet();
  for (final t in targets) {
    if (!installed.contains(t.triple)) {
      await _run(_rustup(), ['target', 'add', t.triple], env: cargoPath(cargo));
    }
    _log('building $t (${t.triple})');
    await _run(
      cargo,
      cargoBuildArgs(t, targetDir),
      cwd: _p('native'),
      env: {
        ...cargoEnv(t, android: android),
        ...cargoPath(cargo),
      },
    );
    final dest = File(_p('packages/data_x_core/native/${t.prebuilt}'));
    if (_dryRun) continue;
    dest.parent.createSync(recursive: true);
    File(cargoOutput(t, targetDir)).copySync(dest.path);
    files[t.prebuilt] = sha256.convert(dest.readAsBytesSync()).toString();
    _log('  ${t.prebuilt}  ${(dest.lengthSync() / 1024).toStringAsFixed(0)} KiB');
  }
  if (_dryRun) return;
  _writeChecksums(version, files);
}

/// Copies the engines in [folder] (the unzipped `engines` artifact of the
/// Engines workflow: `<target>/<lib>` plus `checksums-*.json`) next to the ones
/// built here, after checking their version and SHA-256.
void importEngines(String folder) {
  final version = _currentVersion();
  final sources = [
    for (final f in Directory(folder).listSync().whereType<File>())
      if (RegExp(r'checksums[^/\\]*\.json$').hasMatch(f.path)) f,
  ];
  if (sources.isEmpty) _fail('no checksums*.json in $folder');
  final found = <String, List<int>>{};
  final files = _checksums(version);
  for (final source in sources) {
    final json = jsonDecode(source.readAsStringSync()) as Map<String, Object?>;
    if (json['version'] != version) _fail('${source.path} is for ${json['version']}, this tree is $version');
    for (final MapEntry(key: path, value: sum) in (json['files']! as Map<String, Object?>).entries) {
      final lib = File('$folder/$path');
      // checksums.json of the build host also lists committed engines it did not build.
      if (!lib.existsSync() || !nativeTargets.any((t) => t.prebuilt == path)) continue;
      final bytes = lib.readAsBytesSync();
      if (sha256.convert(bytes).toString() != sum) _fail('checksum mismatch for $path');
      found[path] = bytes;
      files[path] = sum;
    }
  }
  if (found.isEmpty) _fail('no engines in $folder');
  for (final MapEntry(key: path, value: bytes) in found.entries) {
    _log('  $path  ${(bytes.length / 1024).toStringAsFixed(0)} KiB');
    if (_dryRun) continue;
    File(_p('packages/data_x_core/native/$path'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes);
  }
  if (!_dryRun) _writeChecksums(version, files);
}

File get _checksumsFile => File(_p('packages/data_x_core/native/checksums.json'));

/// The recorded checksums for [version]. A new version starts a fresh set:
/// never mix binaries of two versions.
Map<String, Object?> _checksums(String version) {
  if (!_checksumsFile.existsSync()) return {};
  final json = jsonDecode(_checksumsFile.readAsStringSync()) as Map<String, Object?>;
  return {if (json['version'] == version) ...?(json['files'] as Map<String, Object?>?)};
}

void _writeChecksums(String version, Map<String, Object?> files) {
  final sorted = {for (final k in files.keys.toList()..sort()) k: files[k]};
  _checksumsFile.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert({'version': version, 'files': sorted})}\n',
  );
  _log('wrote packages/data_x_core/native/checksums.json (${sorted.length} binaries)');
}

/// Turns the `## Unreleased` section of the root CHANGELOG.md (kept by hand:
/// every change adds its entry there) into `## <version> - <date>`, then
/// copies the file to each package, where pub.dev shows it.
Future<void> changelog(String version) async {
  final root = File(_p('CHANGELOG.md'));
  if (!root.existsSync()) _fail('CHANGELOG.md is missing');
  var text = root.readAsStringSync();
  if (!text.contains('\n## $version ')) {
    final start = text.indexOf('## Unreleased\n');
    final next = start < 0 ? -1 : text.indexOf('\n## ', start + 1);
    final body = start < 0 ? '' : text.substring(start + 14, next < 0 ? text.length : next);
    if (body.trim().isEmpty) {
      _fail('CHANGELOG.md has no entries under "## Unreleased"');
    }
    final date = DateTime.now().toIso8601String().substring(0, 10);
    text = text.replaceFirst('## Unreleased\n', '## $version - $date\n');
    _write(root.path, text);
  } else {
    _log('CHANGELOG.md already has $version');
  }
  for (final pkg in _packages) {
    _write(_p('packages/$pkg/CHANGELOG.md'), text);
  }
}

const _repo = 'https://github.com/haccoo/data_x';
const _raw = 'https://raw.githubusercontent.com/haccoo/data_x/main';

/// Which `## ` sections of the root README each package page shows: `keep`
/// lists them (new sections stay out), `drop` names the ones left out (new
/// sections go in). Contents is rebuilt from what remains.
const _readmeSections = <String, ({Set<String>? keep, Set<String> drop})>{
  'data_x_core': (keep: null, drop: {'Platforms', 'Example app'}),
  'data_x_generator': (
    keep: {'Contents', 'Getting started', 'Tables and queries', 'Relations and includes', 'License', 'A confession'},
    drop: {},
  ),
  'data_x_flutter': (keep: null, drop: {}),
};

/// Writes each package's README.md from the root README.md, adapted for
/// pub.dev, which renders neither GitHub math nor `<picture>` and resolves no
/// relative links:
/// - `<!-- only: core, flutter -->…<!-- /only -->` (inline or on lines of
///   their own) keeps its content only on the named package pages, and
///   `<!-- add: core` … `-->` adds content that GitHub never shows (package
///   names: core, generator, flutter; the root README shows only the first),
/// - [_readmeSections] picks the sections, and Contents lists those left,
/// - `package:data_x_flutter/data_x_flutter.dart` imports become data_x_core's
///   on the core page,
/// - the light/dark `<picture>` logo becomes the badge mark (readable on both),
///   every other `<picture>` (the benchmark charts) its light `<img>`,
/// - best values (`$\color{green}{\text{𝟱.𝟳𝟭}}…$`) become plain bold `**5.71**`,
/// - relative links and image sources point at the GitHub repository.
void readme() {
  final source = File(_p('README.md')).readAsStringSync();
  for (final pkg in _packages) {
    _write(_p('packages/$pkg/README.md'), _readmeFor(pkg, source));
  }
}

String _readmeFor(String pkg, String source) {
  final short = pkg.substring('data_x_'.length);
  bool named(String list) => list.split(',').map((n) => n.trim()).contains(short);
  var text = source
      .replaceAllMapped(RegExp(r'<!-- add: ([\w, ]+)\n(.*?)\n-->', dotAll: true), (m) => named(m[1]!) ? m[2]! : '')
      .replaceAllMapped(
        RegExp(r'<!-- only: ([\w, ]+) -->(.*?)<!-- /only -->', dotAll: true),
        (m) => named(m[1]!) ? m[2]! : '',
      );
  if (text.contains('<!-- only') || text.contains('<!-- add') || text.contains('<!-- /only')) {
    _fail('README.md has an unclosed <!-- only --> or <!-- add --> marker');
  }

  // Sections: the head (before the first `## `), then one chunk per heading.
  final sections = text.split(RegExp(r'(?=^## )', multiLine: true));
  final rule = _readmeSections[pkg]!;
  bool shown(String chunk) {
    if (!chunk.startsWith('## ')) return true;
    final title = chunk.substring(3, chunk.indexOf('\n')).trim();
    return (rule.keep == null || rule.keep!.contains(title)) && !rule.drop.contains(title);
  }

  final kept = sections.where(shown).toList();
  final titles = [
    for (final c in kept)
      if (c.startsWith('## ')) c.substring(3, c.indexOf('\n')).trim(),
  ].where((t) => t != 'Contents');
  String anchor(String t) => t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 -]'), '').replaceAll(' ', '-');
  text = kept.join().replaceFirstMapped(
    RegExp(r'(## Contents\n\n)(?:- \[[^\n]*\n)+'),
    (m) => '${m[1]}${titles.map((t) => '- [$t](#${anchor(t)})\n').join()}',
  );
  if (short == 'core') {
    text = text.replaceAll('package:data_x_flutter/data_x_flutter.dart', 'package:data_x_core/data_x_core.dart');
  }

  text = text.replaceFirstMapped(
    RegExp(r'<picture>.*?</picture>', dotAll: true),
    (_) => '<img src="$_raw/assets/brand/mark.svg" alt="data_x" width="120">',
  );
  text = text.replaceAllMapped(RegExp(r'<picture>.*?(<img [^>]*>).*?</picture>', dotAll: true), (m) => m[1]!);
  text = text.replaceAllMapped(
    RegExp(r'\$\\color\{green\}\{\\text\{([^}]*)\}\}(?:\\Rule\{[^}]*\}\{[^}]*\}\{[^}]*\})?\$'),
    (m) => '**${String.fromCharCodes(m[1]!.runes.map((r) => r >= 0x1D7EC && r <= 0x1D7F5 ? r - 0x1D7EC + 0x30 : r))}**',
  );
  text = text.replaceAll('the best value in each row is in bold green', 'the best value in each row is in bold');
  text = text.replaceAllMapped(RegExp(r'\]\((?!https?:|#|mailto:)([^)\s]+)\)'), (m) => ']($_repo/blob/main/${m[1]})');
  text = text.replaceAllMapped(RegExp(r'(src|srcset)="(?!https?:)([^"]+)"'), (m) => '${m[1]}="$_raw/${m[2]}"');
  if (text.contains(r'\color') || text.contains('<picture>')) {
    _fail('README.md has GitHub-only markup left for pub.dev');
  }

  // Tidy what removed parts leave behind: repeated rules, runs of blank lines.
  text = text
      .replaceAllMapped(RegExp(r'(\n---\n)(?:\s*\n---\n)+'), (m) => m[1]!)
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .replaceAll(RegExp(r'\s*\n---\s*$'), '\n');
  return text.endsWith('\n') ? text : '$text\n';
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

/// version → bindings → check → build → changelog → readme → commit → tag.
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
  readme();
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
  final cargo = RegExp(r'\[workspace\.package\][^\[]*?\nversion\s*=\s*"([^"]*)"')
      .firstMatch(File(_p('native/Cargo.toml')).readAsStringSync())?[1];
  if (versions.length != 1 || versions.single != cargo) {
    _fail('versions disagree (pubspecs: $versions, Cargo: $cargo); run `version` first');
  }
  return cargo!;
}

List<NativeTarget> _selectTargets(List<String> names) {
  if (names.contains('all')) return nativeTargets;
  if (names.isNotEmpty) {
    return [for (final n in names) nativeTargets.where((t) => t.dir == n).firstOrNull ?? _fail('unknown target $n')];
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
  _write(
    file.path,
    replace != null ? text.replaceFirstMapped(pattern, replace) : text.replaceFirst(pattern, replacement!),
  );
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
  final r = await Process.run(
    exe,
    args,
    workingDirectory: cwd ?? _root,
    environment: env,
    runInShell: Platform.isWindows,
  );
  if (r.exitCode != 0) _fail('`$exe ${args.join(' ')}` failed: ${r.stderr}');
  return r.stdout as String;
}
