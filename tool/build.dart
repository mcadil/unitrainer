import 'dart:io';

/// Single-source-of-truth cross-platform build, check, and staging tool for
/// UniTrainer (Windows, Linux, macOS, Android, iOS).
///
/// Uses only `dart:io` so it runs directly via `dart run tool/build.dart`,
/// `./build.sh`, or `.\build.ps1` without requiring a root `pubspec.yaml`.
Future<void> main(List<String> rawArgs) async {
  final options = BuildOptions.parse(rawArgs);
  if (options == null) {
    exitCode = 2;
    return;
  }

  if (options.command == 'help') {
    printUsage();
    return;
  }

  final repoRoot = resolveRepoRoot();
  final runner = BuildRunner(repoRoot: repoRoot, options: options);

  try {
    await runner.execute();
  } on BuildFailure catch (error) {
    stderr.writeln('\nERROR: ${error.message}');
    if (error.hint != null) {
      stderr.writeln('HINT:  ${error.hint}');
    }
    exitCode = error.exitCode;
  }
}

/// Supported CLI targets for `build --target=<name>`.
const Set<String> validTargets = {
  'auto',
  'windows',
  'linux',
  'macos',
  'android-apk',
  'android-aab',
  'ios',
};

/// Supported top-level commands.
const Set<String> validCommands = {
  'doctor',
  'ffi',
  'test',
  'check',
  'build',
  'run',
  'clean',
  'help',
};

/// Parsed CLI configuration for a build script invocation.
class BuildOptions {
  const BuildOptions({
    required this.command,
    required this.release,
    required this.target,
    required this.deviceId,
    required this.skipRust,
    required this.skipFlutter,
    required this.noCodesign,
    required this.dryRun,
  });

  final String command;
  final bool release;
  final String target;
  final String? deviceId;
  final bool skipRust;
  final bool skipFlutter;
  final bool noCodesign;
  final bool dryRun;

  /// Parses raw CLI arguments; returns `null` after printing an error if invalid.
  static BuildOptions? parse(List<String> rawArgs) {
    String? command;
    var release = false;
    var target = 'auto';
    String? deviceId;
    var skipRust = false;
    var skipFlutter = false;
    var noCodesign = false;
    var dryRun = false;

    for (final arg in rawArgs) {
      if (arg == '-h' || arg == '--help') {
        command = 'help';
        continue;
      }
      if (arg == '--release') {
        release = true;
      } else if (arg == '--skip-rust') {
        skipRust = true;
      } else if (arg == '--skip-flutter') {
        skipFlutter = true;
      } else if (arg == '--no-codesign') {
        noCodesign = true;
      } else if (arg == '--dry-run') {
        dryRun = true;
      } else if (arg.startsWith('--target=')) {
        target = arg.substring('--target='.length).trim().toLowerCase();
      } else if (arg.startsWith('--device=')) {
        final value = arg.substring('--device='.length).trim();
        deviceId = value.isEmpty ? null : value;
      } else if (arg.startsWith('-')) {
        stderr.writeln('Unknown flag: $arg');
        printUsage(sink: stderr);
        return null;
      } else if (command == null) {
        command = arg.trim().toLowerCase();
      } else {
        stderr.writeln('Unexpected extra argument: $arg');
        printUsage(sink: stderr);
        return null;
      }
    }

    final resolvedCommand = command ?? 'test';
    if (!validCommands.contains(resolvedCommand)) {
      stderr.writeln('Unknown command: $resolvedCommand');
      printUsage(sink: stderr);
      return null;
    }
    if (!validTargets.contains(target)) {
      stderr.writeln(
        'Unknown target: $target (expected one of: ${validTargets.join(', ')})',
      );
      printUsage(sink: stderr);
      return null;
    }

    return BuildOptions(
      command: resolvedCommand,
      release: release,
      target: target,
      deviceId: deviceId,
      skipRust: skipRust,
      skipFlutter: skipFlutter,
      noCodesign: noCodesign,
      dryRun: dryRun,
    );
  }
}

/// Actionable build error with optional remediation hint.
class BuildFailure implements Exception {
  const BuildFailure(this.message, {this.hint, this.exitCode = 1});

  final String message;
  final String? hint;
  final int exitCode;
}

/// Resolves the repository root from `tool/build.dart` so invocations work
/// regardless of the caller's current working directory.
Directory resolveRepoRoot() {
  final scriptFile = File.fromUri(Platform.script).absolute;
  final toolDir = scriptFile.parent;
  return toolDir.parent;
}

/// Joins path segments using the host platform separator.
String joinPath(List<String> segments) =>
    segments.join(Platform.pathSeparator);

/// Prints CLI usage and cross-platform examples.
void printUsage({IOSink? sink}) {
  final out = sink ?? stdout;
  out.writeln('''
UniTrainer Universal Build Script

Usage:
  ./build.sh [command] [flags]      (Linux / macOS)
  .\\build.ps1 [command] [flags]     (Windows PowerShell)
  dart run tool/build.dart [command] [flags]

Commands:
  doctor    Inspect rustc, cargo, flutter, dart, cargo-ndk, and FFI artifacts
  ffi       Build the native Rust FFI library (app-ffi)
  test      Run cargo test, build app-ffi, pub get, analyze, and flutter test (default)
  check     Full CI gate (fmt, clippy, cargo test, app-ffi, pub get, analyze, flutter test)
  build     Build Rust FFI library + Flutter app and stage native library into bundle
  run       Build app-ffi, fetch Dart deps, and launch `flutter run`
  clean     Run `cargo clean` and `flutter clean`
  help      Show this help message

Flags:
  --release         Build in release profile instead of debug
  --target=<name>   Target for `build`: auto | windows | linux | macos | android-apk | android-aab | ios
  --device=<id>     Device ID forwarded as `-d <id>` for `run`
  --skip-rust       Skip Rust build/test steps
  --skip-flutter    Skip Flutter build/test steps
  --no-codesign     Pass --no-codesign when building unsigned iOS archives
  --dry-run         Print commands and file staging steps without running them

Examples:
  ./build.sh check
  .\\build.ps1 ffi --release
  .\\build.ps1 build --target=windows --release
  ./build.sh build --target=linux
  ./build.sh build --target=android-apk --release
  ./build.sh run --device=linux
''');
}

/// Executes build workflows against [repoRoot] using [options].
class BuildRunner {
  BuildRunner({required this.repoRoot, required this.options});

  final Directory repoRoot;
  final BuildOptions options;

  String get rustDir => joinPath([repoRoot.path, 'rust']);
  String get appDir => joinPath([repoRoot.path, 'app']);
  String get profileName => options.release ? 'release' : 'debug';

  /// Returns the host platform's shared library file name produced by `app-ffi`.
  String get hostFfiFileName => ffiFileNameForOs(
        isWindows: Platform.isWindows,
        isMacOS: Platform.isMacOS,
      );

  /// Full path to the built host FFI library for the selected profile.
  String get hostFfiPath =>
      joinPath([rustDir, 'target', profileName, hostFfiFileName]);

  static String ffiFileNameForOs({
    required bool isWindows,
    required bool isMacOS,
  }) {
    if (isWindows) {
      return 'unitrainer_ffi.dll';
    }
    if (isMacOS) {
      return 'libunitrainer_ffi.dylib';
    }
    return 'libunitrainer_ffi.so';
  }

  Future<void> execute() async {
    switch (options.command) {
      case 'doctor':
        await _runDoctor();
      case 'ffi':
        await _buildHostFfi();
      case 'test':
        await _runTests(fullGate: false);
      case 'check':
        await _runTests(fullGate: true);
      case 'build':
        await _runBuild();
      case 'run':
        await _runApp();
      case 'clean':
        await _runClean();
      default:
        throw BuildFailure('Unhandled command: ${options.command}');
    }
  }

  Future<void> _runDoctor() async {
    stdout.writeln('=== UniTrainer Doctor ===');
    stdout.writeln(
      'Host:       ${Platform.operatingSystem} (${Platform.version.split(' ').first})',
    );
    stdout.writeln('Repo root:  ${repoRoot.path}');
    stdout.writeln('Profile:    $profileName');
    stdout.writeln();

    final rustcOk = await _probeTool('rustc', ['--version']);
    final cargoOk = await _probeTool('cargo', ['--version']);
    await _probeTool('flutter', ['--version']);
    await _probeTool('dart', ['--version']);
    final cargoNdkOk = await _probeTool('cargo', ['ndk', '--version'],
        optional: true, displayName: 'cargo-ndk');

    if (Platform.isWindows && rustcOk) {
      final verbose = await _captureTool('rustc', ['-vV']);
      final hostLine = verbose
          ?.split(RegExp(r'\r?\n'))
          .firstWhere(
            (line) => line.startsWith('host:'),
            orElse: () => '',
          )
          .trim();
      if (hostLine != null && hostLine.isNotEmpty) {
        stdout.writeln('Rust host:  $hostLine');
        if (hostLine.contains('windows-gnu')) {
          stdout.writeln(
            'Note:       GNU toolchain detected (works non-admin with portable WinLibs MinGW-w64).',
          );
        } else if (hostLine.contains('windows-msvc')) {
          stdout.writeln(
            'Note:       MSVC toolchain detected (requires Visual Studio C++ Build Tools).',
          );
        }
      }
    }

    final debugLib =
        File(joinPath([rustDir, 'target', 'debug', hostFfiFileName]));
    final releaseLib =
        File(joinPath([rustDir, 'target', 'release', hostFfiFileName]));
    stdout.writeln();
    stdout.writeln(
      'FFI debug:  ${debugLib.existsSync() ? 'FOUND' : 'missing'} (${debugLib.path})',
    );
    stdout.writeln(
      'FFI rel:    ${releaseLib.existsSync() ? 'FOUND' : 'missing'} (${releaseLib.path})',
    );

    if (!cargoNdkOk) {
      stdout.writeln();
      stdout.writeln(
        'Hint (Android): Install cargo-ndk (`cargo install cargo-ndk`) when building APKs/AABs.',
      );
    }
    if (Platform.isWindows) {
      stdout.writeln(
        'Hint (Non-admin Win 11): `cargo test` / `ffi` / `flutter test` work without admin using GNU Rust; `flutter build windows` needs VS C++ Build Tools.',
      );
    }
    if (Platform.isLinux) {
      stdout.writeln(
        'Hint (Linux desktop): `flutter build linux` requires libgtk-3-dev, clang, cmake, ninja, and pkg-config.',
      );
    }

    if (!rustcOk || !cargoOk) {
      throw const BuildFailure(
        'Rust toolchain (rustc/cargo) is required.',
        hint: 'Install Rust via https://rustup.rs and reopen your terminal.',
      );
    }
  }

  Future<void> _buildHostFfi() async {
    if (options.skipRust) {
      stdout.writeln('Skipping Rust FFI build (--skip-rust).');
      return;
    }
    final args = ['build', '-p', 'app-ffi', if (options.release) '--release'];
    await _runStep('Build Rust FFI ($profileName)', 'cargo', args,
        workingDirectory: rustDir);

    if (!options.dryRun) {
      final artifact = File(hostFfiPath);
      if (!artifact.existsSync()) {
        throw BuildFailure(
          'Expected FFI artifact was not created at $hostFfiPath',
        );
      }
      stdout.writeln('FFI artifact ready: ${artifact.path}');
    } else {
      stdout.writeln('[dry-run] Would verify FFI artifact at: $hostFfiPath');
    }
  }

  Future<void> _runTests({required bool fullGate}) async {
    if (!options.skipRust) {
      if (fullGate) {
        await _runStep(
          'Check Rust formatting',
          'cargo',
          ['fmt', '--all', '--', '--check'],
          workingDirectory: rustDir,
        );
        await _runStep(
          'Run Rust clippy (-D warnings)',
          'cargo',
          ['clippy', '--workspace', '--all-targets', '--', '-D', 'warnings'],
          workingDirectory: rustDir,
        );
      }
      await _runStep(
        'Run Rust workspace tests',
        'cargo',
        ['test', '--workspace'],
        workingDirectory: rustDir,
      );
      await _buildHostFfi();
    }

    if (!options.skipFlutter) {
      final ffiEnv = {'UNITRAINER_FFI_LIB': hostFfiPath};
      await _runStep(
        'Fetch Flutter packages',
        'flutter',
        ['pub', 'get'],
        workingDirectory: appDir,
      );
      await _runStep(
        'Analyze Flutter app',
        'flutter',
        ['analyze'],
        workingDirectory: appDir,
      );
      await _runStep(
        'Run Flutter & FFI integration tests',
        'flutter',
        ['test'],
        workingDirectory: appDir,
        environment: ffiEnv,
      );
    }
  }

  Future<void> _runBuild() async {
    final resolvedTarget = _resolveTarget(options.target);
    stdout.writeln('Build target: $resolvedTarget ($profileName)');

    switch (resolvedTarget) {
      case 'windows':
        await _buildDesktopTarget(
          osLabel: 'windows',
          requiredHost: Platform.isWindows,
          libraryName: 'unitrainer_ffi.dll',
        );
      case 'linux':
        await _buildDesktopTarget(
          osLabel: 'linux',
          requiredHost: Platform.isLinux,
          libraryName: 'libunitrainer_ffi.so',
        );
      case 'macos':
        await _buildDesktopTarget(
          osLabel: 'macos',
          requiredHost: Platform.isMacOS,
          libraryName: 'libunitrainer_ffi.dylib',
        );
      case 'android-apk':
        await _buildAndroidTarget(isBundle: false);
      case 'android-aab':
        await _buildAndroidTarget(isBundle: true);
      case 'ios':
        await _buildIosTarget();
      default:
        throw BuildFailure('Unsupported target: $resolvedTarget');
    }
  }

  String _resolveTarget(String requested) {
    if (requested != 'auto') {
      return requested;
    }
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    if (Platform.isMacOS) return 'macos';
    throw BuildFailure(
      'Cannot auto-detect build target on ${Platform.operatingSystem}.',
      hint: 'Pass --target=<windows|linux|macos|android-apk|android-aab|ios>.',
    );
  }

  Future<void> _buildDesktopTarget({
    required String osLabel,
    required bool requiredHost,
    required String libraryName,
  }) async {
    if (!options.dryRun && !requiredHost) {
      throw BuildFailure(
        'Target "$osLabel" must be built on a $osLabel host (current host: ${Platform.operatingSystem}).',
      );
    }

    final rustLibPath = joinPath([rustDir, 'target', profileName, libraryName]);

    if (!options.skipRust) {
      await _runStep(
        'Build Rust FFI for $osLabel ($profileName)',
        'cargo',
        ['build', '-p', 'app-ffi', if (options.release) '--release'],
        workingDirectory: rustDir,
      );
    }

    if (!options.skipFlutter) {
      await _runStep(
        'Fetch Flutter packages',
        'flutter',
        ['pub', 'get'],
        workingDirectory: appDir,
      );
      await _runStep(
        'Build Flutter $osLabel app ($profileName)',
        'flutter',
        ['build', osLabel, options.release ? '--release' : '--debug'],
        workingDirectory: appDir,
      );
      await _stageDesktopFfiLibrary(
        osLabel: osLabel,
        sourcePath: rustLibPath,
        libraryName: libraryName,
      );
    }
  }

  Future<void> _stageDesktopFfiLibrary({
    required String osLabel,
    required String sourcePath,
    required String libraryName,
  }) async {
    if (osLabel == 'windows') {
      final configDir = options.release ? 'Release' : 'Debug';
      final defaultDest = joinPath([
        appDir,
        'build',
        'windows',
        'x64',
        'runner',
        configDir,
        libraryName,
      ]);
      final armDest = joinPath([
        appDir,
        'build',
        'windows',
        'arm64',
        'runner',
        configDir,
        libraryName,
      ]);
      if (options.dryRun) {
        stdout.writeln('[dry-run] Would copy $sourcePath -> $defaultDest');
        stdout.writeln(
          '[dry-run] (and $armDest if arm64 runner directory exists)',
        );
        return;
      }
      var copiedAny = false;
      for (final dest in [defaultDest, armDest]) {
        if (File(dest).parent.existsSync()) {
          _copyFile(sourcePath, dest);
          copiedAny = true;
        }
      }
      if (!copiedAny) {
        _copyFile(sourcePath, defaultDest);
      }
      return;
    }

    if (osLabel == 'linux') {
      final x64Bundle = joinPath([
        appDir,
        'build',
        'linux',
        'x64',
        profileName,
        'bundle',
        'lib',
        libraryName,
      ]);
      final arm64Bundle = joinPath([
        appDir,
        'build',
        'linux',
        'arm64',
        profileName,
        'bundle',
        'lib',
        libraryName,
      ]);
      if (options.dryRun) {
        stdout.writeln('[dry-run] Would copy $sourcePath -> $x64Bundle');
        stdout.writeln(
          '[dry-run] (or $arm64Bundle on arm64 Linux hosts)',
        );
        return;
      }
      final preferred = Directory(File(arm64Bundle).parent.parent.path).existsSync()
          ? arm64Bundle
          : x64Bundle;
      _copyFile(sourcePath, preferred);
      return;
    }

    if (osLabel == 'macos') {
      final configDir = options.release ? 'Release' : 'Debug';
      final productsDir = Directory(
        joinPath([appDir, 'build', 'macos', 'Build', 'Products', configDir]),
      );
      if (options.dryRun) {
        final placeholder = joinPath([
          productsDir.path,
          '<App>.app',
          'Contents',
          'Frameworks',
          libraryName,
        ]);
        stdout.writeln('[dry-run] Would copy $sourcePath -> $placeholder');
        return;
      }
      final appBundles = productsDir.existsSync()
          ? productsDir
              .listSync()
              .whereType<Directory>()
              .where((dir) => dir.path.endsWith('.app'))
              .toList()
          : <Directory>[];
      if (appBundles.isEmpty) {
        throw BuildFailure(
          'Could not locate built macOS .app bundle in ${productsDir.path}',
        );
      }
      for (final bundle in appBundles) {
        final dest = joinPath(
          [bundle.path, 'Contents', 'Frameworks', libraryName],
        );
        _copyFile(sourcePath, dest);
      }
    }
  }

  Future<void> _buildAndroidTarget({required bool isBundle}) async {
    final jniLibsDir =
        joinPath([appDir, 'android', 'app', 'src', 'main', 'jniLibs']);
    final abis = options.release
        ? const ['arm64-v8a', 'armeabi-v7a']
        : const ['arm64-v8a'];

    if (!options.skipRust) {
      if (!options.dryRun) {
        final hasCargoNdk = await _probeTool(
          'cargo',
          ['ndk', '--version'],
          optional: true,
          displayName: 'cargo-ndk',
        );
        if (!hasCargoNdk) {
          throw const BuildFailure(
            'cargo-ndk is required to cross-compile app-ffi for Android.',
            hint:
                'Install it with `cargo install cargo-ndk` and ensure Android NDK is installed.',
          );
        }
      }
      final args = [
        'ndk',
        for (final abi in abis) ...['-t', abi],
        '-o',
        jniLibsDir,
        'build',
        '-p',
        'app-ffi',
        if (options.release) '--release',
      ];
      await _runStep(
        'Build Rust FFI for Android (${abis.join(', ')}, $profileName)',
        'cargo',
        args,
        workingDirectory: rustDir,
      );
    }

    if (!options.skipFlutter) {
      await _runStep(
        'Fetch Flutter packages',
        'flutter',
        ['pub', 'get'],
        workingDirectory: appDir,
      );
      final flutterSubcommand = isBundle ? 'appbundle' : 'apk';
      await _runStep(
        'Build Flutter Android $flutterSubcommand ($profileName)',
        'flutter',
        ['build', flutterSubcommand, options.release ? '--release' : '--debug'],
        workingDirectory: appDir,
      );
    }
  }

  Future<void> _buildIosTarget() async {
    if (!options.dryRun && !Platform.isMacOS) {
      throw BuildFailure(
        'Target "ios" requires a macOS host with Xcode (current host: ${Platform.operatingSystem}).',
      );
    }

    if (!options.skipRust) {
      await _runStep(
        'Build Rust FFI for iOS (aarch64-apple-ios, $profileName)',
        'cargo',
        [
          'build',
          '-p',
          'app-ffi',
          '--target',
          'aarch64-apple-ios',
          if (options.release) '--release',
        ],
        workingDirectory: rustDir,
      );
    }

    if (!options.skipFlutter) {
      await _runStep(
        'Fetch Flutter packages',
        'flutter',
        ['pub', 'get'],
        workingDirectory: appDir,
      );
      await _runStep(
        'Build Flutter iOS app ($profileName${options.noCodesign ? ', no-codesign' : ''})',
        'flutter',
        [
          'build',
          'ios',
          options.release ? '--release' : '--debug',
          if (options.noCodesign) '--no-codesign',
        ],
        workingDirectory: appDir,
      );
    }
  }

  Future<void> _runApp() async {
    await _buildHostFfi();
    if (!options.skipFlutter) {
      await _runStep(
        'Fetch Flutter packages',
        'flutter',
        ['pub', 'get'],
        workingDirectory: appDir,
      );
      final args = [
        'run',
        if (options.release) '--release',
        if (options.deviceId != null) ...['-d', options.deviceId!],
      ];
      await _runStep(
        'Launch Flutter app',
        'flutter',
        args,
        workingDirectory: appDir,
        environment: {'UNITRAINER_FFI_LIB': hostFfiPath},
      );
    }
  }

  Future<void> _runClean() async {
    if (!options.skipRust) {
      await _runStep('Clean Rust build artifacts', 'cargo', ['clean'],
          workingDirectory: rustDir);
    }
    if (!options.skipFlutter) {
      await _runStep('Clean Flutter build artifacts', 'flutter', ['clean'],
          workingDirectory: appDir);
    }
  }

  void _copyFile(String sourcePath, String destinationPath) {
    final source = File(sourcePath);
    if (!source.existsSync()) {
      throw BuildFailure('Cannot stage missing artifact: $sourcePath');
    }
    final destFile = File(destinationPath);
    destFile.parent.createSync(recursive: true);
    source.copySync(destFile.path);
    stdout.writeln('Staged: $sourcePath -> ${destFile.path}');
  }

  Future<void> _runStep(
    String label,
    String executable,
    List<String> args, {
    required String workingDirectory,
    Map<String, String>? environment,
  }) async {
    final rendered = '$executable ${args.join(' ')}';
    stdout.writeln('\n==> $label');
    stdout.writeln('    cwd: $workingDirectory');
    stdout.writeln('    cmd: $rendered');
    if (environment != null && environment.isNotEmpty) {
      final envSummary =
          environment.entries.map((e) => '${e.key}=${e.value}').join(' ');
      stdout.writeln('    env: $envSummary');
    }

    if (options.dryRun) {
      stdout.writeln('    [dry-run] skipped');
      return;
    }

    final process = await Process.start(
      executable,
      args,
      workingDirectory: workingDirectory,
      environment: environment,
      // Windows resolves `.bat`/`.cmd` shims such as `flutter.bat` through cmd.exe.
      runInShell: Platform.isWindows,
      mode: ProcessStartMode.inheritStdio,
    );
    final exitCode = await process.exitCode;
    if (exitCode != 0) {
      throw BuildFailure(
        'Step "$label" failed with exit code $exitCode: $rendered',
        exitCode: exitCode,
      );
    }
  }

  Future<bool> _probeTool(
    String executable,
    List<String> args, {
    bool optional = false,
    String? displayName,
  }) async {
    final label = displayName ?? executable;
    try {
      final result = await Process.run(
        executable,
        args,
        runInShell: Platform.isWindows,
      );
      if (result.exitCode == 0) {
        final firstLine = result.stdout
            .toString()
            .trim()
            .split(RegExp(r'\r?\n'))
            .first
            .trim();
        stdout.writeln('${label.padRight(11)} OK ($firstLine)');
        return true;
      }
      stdout.writeln(
        '${label.padRight(11)} ${optional ? 'not installed (optional)' : 'MISSING (exit ${result.exitCode})'}',
      );
      return false;
    } on ProcessException {
      stdout.writeln(
        '${label.padRight(11)} ${optional ? 'not installed (optional)' : 'MISSING (not on PATH)'}',
      );
      return false;
    }
  }

  Future<String?> _captureTool(String executable, List<String> args) async {
    try {
      final result = await Process.run(
        executable,
        args,
        runInShell: Platform.isWindows,
      );
      if (result.exitCode == 0) {
        return result.stdout.toString();
      }
    } on ProcessException {
      return null;
    }
    return null;
  }
}
