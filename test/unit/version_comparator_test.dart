import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/utilities/version_comparator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Version.parse', () {
    test('accepts common real-world version strings', () {
      final samples = <String, List<int>>{
        '1.2.3': <int>[1, 2, 3],
        'v1.2.3': <int>[1, 2, 3],
        'V21.7.0': <int>[21, 7, 0],
        '3.11.9': <int>[3, 11, 9],
        '17.0.11+8': <int>[17, 0, 11],
        '1.0.0-beta.2': <int>[1, 0, 0],
        '0.13.0-x64': <int>[0, 13, 0],
        '8.0.404-preview.3': <int>[8, 0, 404],
        'go1.22.4': <int>[1, 22, 4],
        'python 3.12.4': <int>[3, 12, 4],
        '   2.0   ': <int>[2, 0],
        'Node.js v20.11.1': <int>[20, 11, 1],
      };

      samples.forEach((input, expected) {
        final version = Version.parse(input);
        expect(version.numericParts, expected, reason: 'parsing "$input"');
      });
    });

    test('captures build metadata and pre-release identifiers', () {
      final flutter = Version.parse('17.0.11+8');
      expect(flutter.buildMetadata, '8');
      expect(flutter.numericParts, <int>[17, 0, 11]);

      final beta = Version.parse('1.0.0-beta.2');
      expect(beta.preRelease, <String>['beta', '2']);
      expect(beta.isPreRelease, isTrue);
    });

    test('rejects strings without a numeric component', () {
      for (final input in <String>['', '   ', 'latest', 'v', 'release-']) {
        expect(
          () => Version.parse(input),
          throwsA(isA<ValidationException>()),
          reason: 'expected "$input" to be rejected',
        );
      }
    });

    test('tryParseOrNull never throws', () {
      expect(Version.tryParseOrNull('1.2.3'), isTrue);
      expect(Version.tryParseOrNull('garbage'), isFalse);
      expect(Version.tryParseOrNull(null), isFalse);
    });
  });

  group('Version comparison', () {
    test('orders numeric parts, padding missing components', () {
      expect(compareVersionStrings('1.2.3', '1.2.4'), lessThan(0));
      expect(compareVersionStrings('1.10.0', '1.9.9'), greaterThan(0));
      expect(compareVersionStrings('2.0', '2.0.0'), 0);
      expect(compareVersionStrings('1.0.1', '1.0'), greaterThan(0));
    });

    test('orders multi-digit segments numerically, not lexicographically', () {
      expect(compareVersionStrings('3.11.0', '3.9.0'), greaterThan(0));
      expect(compareVersionStrings('20.11.1', '20.9.0'), greaterThan(0));
      expect(compareVersionStrings('17.0.11', '8.0.404'), greaterThan(0));
    });

    test('a pre-release sorts before the matching release', () {
      expect(compareVersionStrings('1.0.0-beta.2', '1.0.0'), lessThan(0));
      expect(compareVersionStrings('8.0.404-preview.3', '8.0.404'), lessThan(0));
    });

    test('build metadata does not change ordering', () {
      expect(compareVersionStrings('17.0.11+8', '17.0.11'), 0);
    });

    test('unparseable values sort before parseable ones without throwing', () {
      expect(compareVersionStrings('nightly', '1.0.0'), lessThan(0));
      expect(compareVersionStrings('1.0.0', 'nightly'), greaterThan(0));
      expect(compareVersionStrings('alpha', 'beta'), lessThan(0));
    });

    test('isNewerThan and isOlderThan follow compareTo', () {
      final newer = Version.parse('2.1.0');
      final older = Version.parse('2.0.10');
      expect(newer.isNewerThan(older), isTrue);
      expect(older.isOlderThan(newer), isTrue);
      expect(newer.isOlderThan(newer), isFalse);
    });

    test('equality is defined by semantic ordering', () {
      expect(Version.parse('2.0'), Version.parse('2.0.0'));
      expect(Version.parse('2.0').hashCode, Version.parse('2.0.0').hashCode);
    });
  });

  group('short and normalized', () {
    test('short pads to three components', () {
      expect(Version.parse('2').short, '2.0.0');
      expect(Version.parse('2.4').short, '2.4.0');
      expect(Version.parse('2.4.7').short, '2.4.7');
      expect(Version.parse('2.4.7.9').short, '2.4.7');
    });

    test('normalized keeps extra numeric parts', () {
      expect(Version.parse('1.2.3.4').normalized, '1.2.3.4');
      expect(Version.parse('2.0').normalized, '2.0');
    });
  });

  group('collection helpers', () {
    test('sortVersions is stable for duplicates and does not mutate input', () {
      final input = <String>['3.0.0', '1.0.0', '2.0.0', '1.0.0'];
      final ascending = sortVersions(input);
      expect(ascending, <String>['1.0.0', '1.0.0', '2.0.0', '3.0.0']);
      expect(input, <String>['3.0.0', '1.0.0', '2.0.0', '1.0.0']);

      final descending = sortVersions(input, descending: true);
      expect(descending.first, '3.0.0');
      expect(descending.last, '1.0.0');
    });

    test('sortVersions tolerates unparseable entries', () {
      final sorted = sortVersions(<String>['nightly', '1.2.0', 'unknown', '1.0.0']);
      // Unparseable values form a group that sorts first, alphabetically;
      // parseable values follow in semantic order.
      expect(sorted, <String>['nightly', 'unknown', '1.0.0', '1.2.0']);
    });

    test('comparisons form a total order including unparseable values', () {
      // Antisymmetry and transitivity are what make sort() deterministic.
      expect(compareVersionStrings('nightly', '1.0.0'), isNegative);
      expect(compareVersionStrings('1.0.0', 'nightly'), isPositive);
      expect(compareVersionStrings('nightly', 'nightly'), 0);
      expect(compareVersionStrings('alpha', 'beta'), isNegative);
      expect(compareVersionStrings('beta', 'alpha'), isPositive);
      expect(compareVersionStrings('unknown', 'alpha'), isPositive);
    });

    test('latestVersion returns null for an empty or unparseable set', () {
      expect(latestVersion(const <String>[]), isNull);
      expect(latestVersion(<String>['1.0.0', '3.2.1', '2.0.0']), '3.2.1');
      expect(latestVersion(<String>['1.5.0-beta']), '1.5.0-beta');
    });

    test('latestVersion ignores pre-releases correctly', () {
      expect(
        latestVersion(<String>['1.4.0', '1.5.0-beta.1', '1.3.9']),
        '1.5.0-beta.1',
      );
    });
  });
}
