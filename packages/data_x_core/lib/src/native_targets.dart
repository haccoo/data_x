// Engine build targets, shared by hook/build.dart and the release tool
// (tool/release.dart) so prebuilt binaries are built exactly like source builds.
// Dependency-free on purpose: the release tool imports it by path. It lives in
// lib/src (not exported) because pub.dev allows only hook entry points in hook/.

import 'dart:io';

/// One engine binary: a Rust target triple and where its prebuilt lives.
final class const NativeTarget(
  /// Rust target triple.
  final String triple,

  /// `macos`, `ios`, `android`, `linux` or `windows` (code_assets `OS.name`).
  final String os,

  /// `arm64`, `x64`, `arm` or `ia32`.
  final String arch, {
  final bool simulator = false,
}) {
  /// Folder under `packages/data_x_core/native/`.
  String get dir => '$os-$arch${simulator ? '-sim' : ''}';

  String get libFile => switch (os) {
    'windows' => 'data_x.dll',
    'macos' || 'ios' => 'libdata_x.dylib',
    _ => 'libdata_x.so',
  };

  bool get isApple => os == 'macos' || os == 'ios';

  /// Path of the prebuilt relative to `native/`, as keyed in checksums.json.
  String get prebuilt => '$dir/$libFile';

  @override
  String toString() => dir;
}

/// Every target data_x ships.
const List<NativeTarget> nativeTargets = [
  NativeTarget('aarch64-apple-darwin', 'macos', 'arm64'),
  NativeTarget('x86_64-apple-darwin', 'macos', 'x64'),
  NativeTarget('aarch64-apple-ios', 'ios', 'arm64'),
  NativeTarget('aarch64-apple-ios-sim', 'ios', 'arm64', simulator: true),
  NativeTarget('x86_64-apple-ios', 'ios', 'x64', simulator: true),
  NativeTarget('aarch64-linux-android', 'android', 'arm64'),
  NativeTarget('armv7-linux-androideabi', 'android', 'arm'),
  NativeTarget('x86_64-linux-android', 'android', 'x64'),
  NativeTarget('i686-linux-android', 'android', 'ia32'),
  NativeTarget('aarch64-unknown-linux-gnu', 'linux', 'arm64'),
  NativeTarget('x86_64-unknown-linux-gnu', 'linux', 'x64'),
  NativeTarget('aarch64-pc-windows-msvc', 'windows', 'arm64'),
  NativeTarget('x86_64-pc-windows-msvc', 'windows', 'x64'),
];

NativeTarget? findTarget(String os, String arch, {bool simulator = false}) {
  for (final t in nativeTargets) {
    if (t.os == os && t.arch == arch && t.simulator == simulator) return t;
  }
  return null;
}

/// Minimum OS versions of prebuilt binaries (Flutter 3.50 defaults).
const prebuiltIOSVersion = '15.0';
const prebuiltMacOSVersion = '12.0';
const prebuiltAndroidApi = 24;

/// A C toolchain for Android targets.
final class const AndroidToolchain(final String clang, final String ar, final int api);

/// Environment for `cargo build` of [t]. [appleVersion] is the deployment
/// target (`major.minor`); [android] is required for Android targets.
Map<String, String> cargoEnv(NativeTarget t, {String? appleVersion, AndroidToolchain? android}) {
  final env = <String, String>{};
  final key = t.triple.toUpperCase().replaceAll('-', '_');
  final rustflags = <String>[];
  if (t.isApple) {
    env[t.os == 'macos' ? 'MACOSX_DEPLOYMENT_TARGET' : 'IPHONEOS_DEPLOYMENT_TARGET'] =
        appleVersion ?? (t.os == 'macos' ? prebuiltMacOSVersion : prebuiltIOSVersion);
    // The SDKs rewrite the install name when bundling, which needs header padding.
    rustflags
      ..add('-Clink-arg=-Wl,-install_name,@rpath/${t.libFile}')
      ..add('-Clink-arg=-Wl,-headerpad_max_install_names');
  }
  if (t.os == 'android') {
    if (android != null) {
      final clangTarget = t.triple == 'armv7-linux-androideabi' ? 'armv7a-linux-androideabi' : t.triple;
      env['CARGO_TARGET_${key}_LINKER'] = android.clang;
      env['CARGO_TARGET_${key}_AR'] = android.ar;
      rustflags.add('-Clink-arg=--target=$clangTarget${android.api}');
    }
    // 16 KiB page alignment (required for Android 15+ devices with 16 KiB pages).
    rustflags.add('-Clink-arg=-Wl,-z,max-page-size=16384');
  }
  if (rustflags.isNotEmpty) env['CARGO_TARGET_${key}_RUSTFLAGS'] = rustflags.join(' ');
  return env;
}

List<String> cargoBuildArgs(NativeTarget t, String targetDir) => [
  'build',
  '--release',
  '--locked',
  '-p',
  'data_x_ffi',
  '--target',
  t.triple,
  '--target-dir',
  targetDir,
];

/// Where cargo puts the library of [t] under [targetDir].
String cargoOutput(NativeTarget t, String targetDir) =>
    '$targetDir${Platform.pathSeparator}${t.triple}${Platform.pathSeparator}release${Platform.pathSeparator}${t.libFile}';

/// cargo from [configured], PATH, or the standard rustup locations (GUI builds
/// often run without the shell PATH).
String? findCargo([String? configured]) {
  if (configured != null) return configured;
  final exe = Platform.isWindows ? 'cargo.exe' : 'cargo';
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  final candidates = [
    ...?Platform.environment['PATH']?.split(Platform.isWindows ? ';' : ':').map((d) => '$d/$exe'),
    if (Platform.environment['CARGO_HOME'] case final h?) '$h/bin/$exe',
    if (home != null) '$home/.cargo/bin/$exe',
    '/opt/homebrew/opt/rustup/bin/$exe',
    '/usr/local/opt/rustup/bin/$exe',
  ];
  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  return null;
}

/// Environment that lets rustup's proxies find rustc next to [cargo].
Map<String, String> cargoPath(String cargo) {
  final sep = Platform.isWindows ? ';' : ':';
  return {
    'PATH': [File(cargo).parent.path, ?Platform.environment['PATH']].join(sep),
  };
}

/// Reads `version:` from a pubspec.yaml.
String? pubspecVersion(String pubspec) =>
    RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)?.group(1);
