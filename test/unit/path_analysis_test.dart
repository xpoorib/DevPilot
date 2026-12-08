import 'dart:io';

import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/services/system_environment_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('analysePathValue', () {
    test('detects duplicates, missing directories and empty entries', () {
      final existing = Directory.systemTemp.createTempSync('devpilot_path_test');
      addTearDown(() => existing.deleteSync(recursive: true));
      final missing = p.join(existing.path, 'does-not-exist');
      final scope = EnvironmentScope.user;
      final separator = Platform.isWindows ? ';' : ':';

      final raw = <String>[
        existing.path,
        missing,
        existing.path, // duplicate
        '   ', // empty
        '"${existing.path}"', // duplicate after quote stripping
      ].join(separator);

      final analysis = analysePathValue(raw, scope);

      expect(analysis.entries, hasLength(4));
      expect(analysis.emptyCount, 1);
      expect(analysis.duplicateCount, 2);
      expect(analysis.missingCount, 1);
      expect(analysis.isHealthy, isFalse);
      expect(analysis.duplicateValues, contains(existing.path));
      expect(analysis.missingValues, contains(missing));
    });

    test('reports a healthy PATH when every entry exists exactly once', () {
      final first = Directory.systemTemp.createTempSync('devpilot_path_a');
      final second = Directory.systemTemp.createTempSync('devpilot_path_b');
      addTearDown(() {
        first.deleteSync(recursive: true);
        second.deleteSync(recursive: true);
      });
      final separator = Platform.isWindows ? ';' : ':';
      final analysis = analysePathValue('${first.path}$separator${second.path}', EnvironmentScope.user);
      expect(analysis.isHealthy, isTrue);
      expect(analysis.entries, hasLength(2));
    });

    test('cleanedValue removes duplicates and blank entries in order', () {
      final first = Directory.systemTemp.createTempSync('devpilot_path_c');
      addTearDown(() => first.deleteSync(recursive: true));
      final separator = Platform.isWindows ? ';' : ':';
      final raw = <String>[first.path, first.path, '  '].join(separator);

      final analysis = analysePathValue(raw, EnvironmentScope.user);
      expect(analysis.cleanedValue, first.path);
    });

    test('marks DevPilot-managed entries', () {
      // The entry must contain a ':' only as a separator, so a Windows drive
      // letter is avoided on POSIX hosts where ':' splits the value.
      final managed = Platform.isWindows
          ? r'C:\Users\me\AppData\Local\DevPilot\tools\nodejs\20.11.1'
          : '/home/me/.local/share/DevPilot/tools/nodejs/20.11.1';
      final analysis = analysePathValue(managed, EnvironmentScope.user);
      expect(analysis.entries.single.isDevPilotManaged, isTrue);
    });
  });

  group('PathAnalysis.normalizeEntry', () {
    test('lower-cases and strips trailing separators', () {
      // Entries are lower-cased and forward slashes become backslashes before
      // trailing separators are stripped.
      expect(PathAnalysis.normalizeEntry(r'C:\Tools\NodeJS\'), r'c:\tools\nodejs');
      expect(PathAnalysis.normalizeEntry('/usr/local/bin/'), r'\usr\local\bin');
    });

    test('treats case variants as the same entry', () {
      expect(
        PathAnalysis.normalizeEntry(r'C:\TOOLS\nodejs'),
        PathAnalysis.normalizeEntry(r'c:\tools\NodeJS'),
      );
    });
  });
}
