import 'dart:io';

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/utilities/path_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('PathValidator.validate', () {
    test('returns a normalised absolute path', () {
      final result = PathValidator.validate('some/../valid/path');
      expect(p.isAbsolute(result), isTrue);
      expect(result.contains('..'), isFalse);
    });

    test('rejects empty input', () {
      expect(
        () => PathValidator.validate('   '),
        throwsA(isA<PathValidationException>()),
      );
    });

    test('normalises traversal out of a relative path', () {
      // `validate` normalises rather than rejecting: a relative path becomes
      // absolute, so nothing above the filesystem root can survive.
      final resolved = PathValidator.validate('../../etc/passwd');
      expect(p.isAbsolute(resolved), isTrue);
      expect(resolved.contains('..'), isFalse);
    });

    test('assertInside rejects a path outside the root', () {
      final root = Directory.systemTemp.createTempSync('devpilot_root');
      addTearDown(() => root.deleteSync(recursive: true));
      expect(
        () => PathValidator.assertInside(
          p.join(Directory.systemTemp.path, 'elsewhere', 'file'),
          root.path,
          operation: 'write',
        ),
        throwsA(isA<PathValidationException>()),
      );
    });

    test('rejects control characters', () {
      expect(
        () => PathValidator.validate('C:\\dev\u0000\\tool'),
        throwsA(isA<PathValidationException>()),
      );
    });
  });

  group('PathValidator.validateDirectoryName', () {
    test('accepts normal directory names', () {
      for (final name in <String>['nodejs', 'python-3.12', 'openjdk_21', 'a']) {
        expect(PathValidator.validateDirectoryName(name), name);
      }
    });

    test('rejects separators, traversal markers and reserved names', () {
      for (final name in <String>[
        '..',
        '.',
        'a/b',
        r'a\b',
        'con',
        'NUL',
        'com1',
        'name?',
        'name*',
      ]) {
        expect(
          () => PathValidator.validateDirectoryName(name),
          throwsA(isA<PathValidationException>()),
          reason: 'expected "$name" to be rejected',
        );
      }
    });

    test('rejects overly long names', () {
      expect(
        () => PathValidator.validateDirectoryName('a' * 121),
        throwsA(isA<PathValidationException>()),
      );
    });
  });

  group('PathValidator.isInside / assertInside', () {
    final root = p.join(filesystemRoot(), 'DevPilot', 'tools');

    test('accepts the root itself and descendants', () {
      expect(PathValidator.isInside(root, root), isTrue);
      expect(PathValidator.isInside(p.join(root, 'nodejs', '20.11.1'), root), isTrue);
    });

    test('rejects siblings and parent traversal', () {
      expect(PathValidator.isInside(p.join(root, '..', 'evil'), root), isFalse);
      expect(PathValidator.isInside(p.join(filesystemRoot(), 'Windows'), root), isFalse);
    });

    test('is case-insensitive on the compared prefix', () {
      final upper = p.join(filesystemRoot(), 'DEVPILOT', 'TOOLS', 'NodeJS');
      expect(PathValidator.isInside(upper, root), isTrue);
    });

    test('assertInside throws with a descriptive message', () {
      expect(
        () => PathValidator.assertInside(
          p.join(filesystemRoot(), 'Windows', 'System32'),
          root,
          operation: 'delete',
        ),
        throwsA(
          isA<PathValidationException>().having(
            (error) => error.message,
            'message',
            contains('delete'),
          ),
        ),
      );
    });
  });

  group('PathValidator.looksLikeVersion', () {
    test('accepts real release version strings', () {
      for (final version in <String>[
        '1.2.3',
        '20.11.1',
        '3.12.4',
        '17.0.11+8',
        '1.0.0-beta.2',
        '8.0.404-preview.3',
        '1.24.3_2',
      ]) {
        expect(PathValidator.looksLikeVersion(version), isTrue, reason: version);
      }
    });

    test('rejects separators, traversal and non-numeric prefixes', () {
      for (final version in <String>[
        'latest',
        'v1.2.3',
        '../etc',
        '1.2/3',
        r'1.2\3',
        '1..2',
        '',
      ]) {
        expect(PathValidator.looksLikeVersion(version), isFalse, reason: version);
      }
    });
  });

  group('PathValidator.looksLikeExecutable', () {
    test('accepts Windows executables and scripts', () {
      for (final file in <String>[
        r'C:\tools\node.exe',
        'run.bat',
        'run.cmd',
        'app.jar',
        'script.ps1',
      ]) {
        expect(PathValidator.looksLikeExecutable(file), isTrue, reason: file);
      }
    });

    test('rejects documents and unknown extensions', () {
      for (final file in <String>['notes.txt', 'readme.md', 'binary', 'a.dll.backup']) {
        expect(PathValidator.looksLikeExecutable(file), isFalse, reason: file);
      }
    });
  });

  group('PathValidator.cleanPathEntry', () {
    test('strips surrounding quotes and whitespace', () {
      expect(PathValidator.cleanPathEntry('  "C:\\Program Files\\tool"  '), r'C:\Program Files\tool');
      expect(PathValidator.cleanPathEntry('C:\\tools'), r'C:\tools');
    });

    test('leaves unbalanced quotes alone', () {
      expect(PathValidator.cleanPathEntry('"C:\\tools'), '"C:\\tools');
    });

    test('returns an empty string for an empty entry', () {
      expect(PathValidator.cleanPathEntry('   '), '');
    });
  });
}

/// The filesystem root for the current platform, used to build absolute test
/// paths that behave identically on Windows and POSIX.
String filesystemRoot() => p.rootPrefix(p.absolute('.'));
