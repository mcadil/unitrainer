import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Future<ProcessResult> _runBuildScript(List<String> args) {
  return Process.run(
    'dart',
    ['run', '../tool/build.dart', ...args],
    runInShell: Platform.isWindows,
  );
}

void main() {
  test('--help prints all documented commands and exits 0', () async {
    final result = await _runBuildScript(['--help']);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final out = result.stdout.toString();
    for (final cmd in ['doctor', 'ffi', 'test', 'check', 'build', 'run', 'clean']) {
      expect(out, contains(cmd));
    }
  });

  test('rejects unknown commands and unknown flags cleanly', () async {
    final badCmd = await _runBuildScript(['bogus']);
    expect(badCmd.exitCode, isNonZero);
    expect(badCmd.stderr.toString(), contains('Unknown command'));

    final badFlag = await _runBuildScript(['check', '--nope']);
    expect(badFlag.exitCode, isNonZero);
    expect(badFlag.stderr.toString(), contains('Unknown flag'));
  });

  test('check --dry-run plans full Rust and Flutter CI gate', () async {
    final result = await _runBuildScript(['check', '--dry-run']);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final out = result.stdout.toString();
    expect(out, contains('cargo fmt --all -- --check'));
    expect(out, contains('cargo clippy --workspace --all-targets -- -D warnings'));
    expect(out, contains('cargo test --workspace'));
    expect(out, contains('cargo build -p app-ffi'));
    expect(out, contains('flutter analyze'));
    expect(out, contains('flutter test'));
  });

  test('build dry-runs plan Windows, Linux, and Android staging accurately',
      () async {
    final win = await _runBuildScript(
      ['build', '--target=windows', '--release', '--dry-run'],
    );
    expect(win.exitCode, 0, reason: win.stderr.toString());
    expect(win.stdout.toString(), contains('unitrainer_ffi.dll'));
    expect(win.stdout.toString(), contains('flutter build windows --release'));

    final linux = await _runBuildScript(
      ['build', '--target=linux', '--dry-run'],
    );
    expect(linux.exitCode, 0, reason: linux.stderr.toString());
    expect(linux.stdout.toString(), contains('libunitrainer_ffi.so'));
    expect(linux.stdout.toString(), contains('flutter build linux --debug'));

    final android = await _runBuildScript(
      ['build', '--target=android-apk', '--dry-run'],
    );
    expect(android.exitCode, 0, reason: android.stderr.toString());
    expect(android.stdout.toString(), contains('cargo ndk'));
    expect(android.stdout.toString(), contains('flutter build apk --debug'));

    final macos = await _runBuildScript(
      ['build', '--target=macos', '--release', '--dry-run'],
    );
    expect(macos.exitCode, 0, reason: macos.stderr.toString());
    expect(macos.stdout.toString(), contains('libunitrainer_ffi.dylib'));
    expect(macos.stdout.toString(), contains('flutter build macos --release'));

    final ios = await _runBuildScript(
      ['build', '--target=ios', '--release', '--no-codesign', '--dry-run'],
    );
    expect(ios.exitCode, 0, reason: ios.stderr.toString());
    expect(ios.stdout.toString(), contains('aarch64-apple-ios'));
    expect(
      ios.stdout.toString(),
      contains('flutter build ios --release --no-codesign'),
    );
  });
}
