import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:devpilot/adapters/package_managers/winget_adapter.dart';
import 'package:devpilot/core/security/command_policy.dart';
import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/process_runner.dart';

void main() {
  late Directory logDirectory;
  late WingetAdapter adapter;
  late OperationLog log;

  setUp(() async {
    logDirectory = Directory.systemTemp.createTempSync('devpilot_winget_test');
    adapter = WingetAdapter(processRunner: ProcessRunner());
    log = await OperationLog.create(logDirectory.path, operationName: 'winget-test');
  });

  tearDown(() async {
    await log.close();
    if (logDirectory.existsSync()) logDirectory.deleteSync(recursive: true);
  });

  group('installation arguments', () {
    test('install pins the exact id from the winget source', () {
      final args = adapter.installArguments('OpenJS.NodeJS.LTS');
      expect(args.first, 'install');
      expect(
        args,
        containsAllInOrder(<String>['--id', 'OpenJS.NodeJS.LTS', '--exact']),
      );
      expect(args, containsAllInOrder(<String>['--source', 'winget']));
      expect(args, contains('--disable-interactivity'));
    });

    test('uninstall and upgrade are exact and non-interactive', () {
      final uninstall = adapter.uninstallArguments('OpenJS.NodeJS.LTS');
      expect(uninstall.first, 'uninstall');
      expect(
        uninstall,
        containsAllInOrder(<String>['--id', 'OpenJS.NodeJS.LTS', '--exact']),
      );
      expect(uninstall, contains('--disable-interactivity'));

      final upgrade = adapter.upgradeArguments('OpenJS.NodeJS.LTS');
      expect(upgrade.first, 'upgrade');
      expect(upgrade, contains('--disable-interactivity'));
    });

    test('agreement flags are opt-in, never automatic', () {
      final defaults = adapter.installArguments('Python.Python.3.12');
      final optIn = WingetAdapter(processRunner: ProcessRunner(), acceptAgreements: true)
          .installArguments('Python.Python.3.12');

      expect(defaults.any((a) => a.contains('accept-package-agreements')), isFalse);
      expect(optIn.any((a) => a.contains('accept-package-agreements')), isTrue);
    });

    test('every generated argument passes the command policy', () {
      const policy = CommandPolicy();
      for (final id in <String>['OpenJS.NodeJS.LTS', 'Python.Python.3.12', 'Git.Git']) {
        expect(() => policy.validateArguments(adapter.installArguments(id)), returnsNormally);
        expect(() => policy.validateArguments(adapter.uninstallArguments(id)), returnsNormally);
        expect(() => policy.validateArguments(adapter.upgradeArguments(id)), returnsNormally);
      }
      expect(() => policy.validateExecutable(adapter.executableName), returnsNormally);
    });
  });

  group('policy enforcement', () {
    test('rejects a package id attempting command chaining before spawning', () async {
      // The adapter must refuse the command rather than pass it to a shell.
      final result =
          await adapter.install('OpenJS.NodeJS.LTS && calc.exe', log: log);
      expect(result.success, isFalse);
      expect(result.message.toLowerCase(), contains('policy'));
    });

    test('rejects an argument containing a pipe or redirect', () async {
      final result = await adapter.install(r'pkg|out.txt', log: log);
      expect(result.success, isFalse);
      expect(result.message.toLowerCase(), contains('policy'));
    });
  });

  group('availability metadata', () {
    test('declares a stable id, executable and platform support', () {
      expect(adapter.id, 'winget');
      expect(adapter.executableName, 'winget');
      expect(adapter.versionArguments, <String>['--version']);
      expect(adapter.supportedOperations, containsAll(<String>['install', 'uninstall', 'update']));
    });

    test('executable candidates include Windows extensions on Windows', () {
      final candidates = adapter.executableCandidates;
      expect(candidates.first, 'winget');
      if (Platform.isWindows) {
        expect(candidates, contains('winget.exe'));
      }
    });
  });
}
