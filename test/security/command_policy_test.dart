import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/security/command_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const policy = CommandPolicy();

  group('executable allowlist', () {
    test('accepts catalogue executables in bare and absolute forms', () {
      for (final executable in <String>[
        'node',
        'npm',
        'python',
        'dotnet',
        'winget',
        'powershell',
        r'C:\Program Files\nodejs\node.exe',
        '/usr/bin/dart',
        'choco.exe',
        'pwsh.ps1',
      ]) {
        expect(() => policy.validateExecutable(executable), returnsNormally, reason: executable);
      }
    });

    test('rejects anything outside the allowlist', () {
      for (final executable in <String>[
        'evil',
        'curl',
        'certutil',
        'rm',
        '',
      ]) {
        expect(
          () => policy.validateExecutable(executable),
          throwsA(isA<ValidationException>()),
          reason: executable,
        );
      }
    });

    test('strips a single executable extension before matching', () {
      expect(() => policy.validateExecutable('winget.exe'), returnsNormally);
      expect(() => policy.validateExecutable('winget.ps1'), returnsNormally);
      expect(
        () => policy.validateExecutable('winget.cmd.exe'),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('argument validation', () {
    test('accepts ordinary arguments', () {
      final args = <String>['install', '--id', 'OpenJS.NodeJS.LTS', '--exact', r'C:\dev\app'];
      expect(policy.validateArguments(args), args);
    });

    test('rejects shell metacharacters outright', () {
      for (final argument in <String>[
        'a && b',
        'a;rm -rf /',
        'a | b',
        r'a $(whoami)',
        'a `id`',
        'a > out.txt',
        'a < in.txt',
        'line\nbreak',
        'carriage\rreturn',
        'nul\u0000byte',
      ]) {
        expect(
          () => policy.validateArguments(<String>[argument]),
          throwsA(isA<ValidationException>()),
          reason: 'argument "$argument"',
        );
      }
    });

    test('rejects overlong arguments and too many arguments', () {
      expect(
        () => policy.validateArguments(<String>['x' * 2049]),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => policy.validateArguments(List<String>.filled(25, 'ok')),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('mutation classification', () {
    test('flags installers as mutating', () {
      for (final executable in <String>['winget', 'choco', 'npm', 'pip', r'C:\x\dotnet.exe']) {
        expect(policy.isMutating(executable), isTrue, reason: executable);
      }
    });

    test('leaves read-only probes alone', () {
      for (final executable in <String>['node', 'python', 'where', 'reg', 'python.exe']) {
        expect(policy.isMutating(executable), isFalse, reason: executable);
      }
    });

    test('treats version-control and shell binaries as mutating', () {
      // `git` can rewrite the working tree and `powershell` can do anything, so
      // both belong in the mutating set even though they are often read-only.
      for (final executable in <String>['git', 'pwsh', r'C:\tools\git.exe']) {
        expect(policy.isMutating(executable), isTrue, reason: executable);
      }
    });
  });
}
