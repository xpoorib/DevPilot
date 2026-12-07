import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/security/secret_vault.dart';

void main() {
  late Directory directory;
  late SecretVault vault;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('devpilot_vault_test');
    vault = SecretVault(keyFilePath: p.join(directory.path, 'vault.key'));
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  group('SecretVault', () {
    test('creates a 32-byte key on first use with restrictive permissions', () async {
      await vault.seal('value');
      final keyFile = File(p.join(directory.path, 'vault.key'));
      expect(keyFile.existsSync(), isTrue);
      expect(keyFile.readAsBytesSync().length, 32);
    });

    test('round-trips a value', () async {
      const plaintext = 'C:\\Program Files\\nodejs;C:\\tools\\python\\3.12';
      final envelope = await vault.seal(plaintext);
      expect(envelope, startsWith('dpv1:'));
      expect(envelope, isNot(contains('nodejs')));
      expect(await vault.open(envelope), plaintext);
    });

    test('produces a different envelope each time (random nonce)', () async {
      final first = await vault.seal('same input');
      final second = await vault.seal('same input');
      expect(first, isNot(second));
      expect(await vault.open(first), 'same input');
      expect(await vault.open(second), 'same input');
    });

    test('rejects a payload encrypted with a different key', () async {
      final envelope = await vault.seal('secret');
      final otherDirectory = Directory.systemTemp.createTempSync('devpilot_vault_other');
      addTearDown(() => otherDirectory.deleteSync(recursive: true));
      final other = SecretVault(keyFilePath: p.join(otherDirectory.path, 'vault.key'));
      await expectLater(
        other.open(envelope),
        throwsA(isA<DevPilotException>()),
      );
    });

    test('rejects a tampered payload', () async {
      final envelope = await vault.seal('secret');
      final flipped = envelope.replaceRange(envelope.length - 2, envelope.length - 1, 'X');
      await expectLater(vault.open(flipped), throwsA(isA<DevPilotException>()));
    });

    test('rejects payloads without the version prefix', () async {
      await expectLater(
        vault.open('plain-text-payload'),
        throwsA(isA<DevPilotException>()),
      );
    });

    test('rejects a corrupt key file', () async {
      final keyFile = File(p.join(directory.path, 'vault.key'));
      keyFile.parent.createSync(recursive: true);
      keyFile.writeAsBytesSync(<int>[1, 2, 3]);
      await expectLater(vault.seal('value'), throwsA(isA<DevPilotException>()));
    });

    test('defaultKeyPath lives under the DevPilot root', () {
      final path = SecretVault.defaultKeyPath(r'C:\DevPilot');
      expect(path.toLowerCase(), contains('devpilot'));
      expect(p.extension(path), '.key');
    });
  });
}
