/// At-rest encryption for environment backups and other sensitive payloads.
///
/// Threat model: DevPilot stores backups it created itself; the encryption key
/// lives in a file only the current user can read inside the DevPilot data
/// directory. This protects against casual inspection of the SQLite file and
/// against backups being shared accidentally. It is *not* a substitute for OS
/// credential isolation: an attacker with read access to the user profile can
/// read both the key and the data.
///
/// The construction is a keyed stream cipher built from SHA-256 in counter mode
/// with a random 128-bit nonce and a HMAC-SHA256 tag over the ciphertext
/// (encrypt-then-MAC). It uses `package:crypto` only, which keeps the dependency
/// footprint small and the implementation auditable.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';

/// Encrypts and decrypts small JSON payloads with a per-installation key.
class SecretVault {
  SecretVault({required this.keyFilePath});

  /// Location of the raw 32-byte key.
  final String keyFilePath;

  static const int _keyLength = 32;
  static const int _nonceLength = 16;
  static const int _tagLength = 32;
  static const String _prefix = 'dpv1:';

  Uint8List? _cachedKey;

  /// Loads the key, creating it with restrictive permissions if missing.
  Future<Uint8List> _key() async {
    if (_cachedKey != null) return _cachedKey!;
    final file = File(keyFilePath);
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      if (bytes.length != _keyLength) {
        throw const DevPilotException(
          'The DevPilot encryption key is corrupt.',
          code: 'devpilot.vault.invalid_key',
          details: 'Expected a 32-byte key file.',
        );
      }
      _cachedKey = bytes;
      return bytes;
    }
    await file.parent.create(recursive: true);
    final random = Random.secure();
    final key = Uint8List.fromList(
      List<int>.generate(_keyLength, (_) => random.nextInt(256)),
    );
    await file.writeAsBytes(key, flush: true);
    await _restrictPermissions(file);
    _cachedKey = key;
    return key;
  }

  Future<void> _restrictPermissions(File file) async {
    if (Platform.isWindows) {
      // NTFS ACLs are tightened by the installer/owner; icacls is invoked so the
      // key is not readable by other local users on shared machines.
      try {
        await Process.run('icacls', <String>[
          file.path,
          '/inheritance:r',
          '/grant:r',
          '%USERNAME%:F',
        ]);
      } on ProcessException {
        // Non-fatal: the file still lives inside the per-user AppData folder.
      }
    } else {
      try {
        await Process.run('chmod', <String>['600', file.path]);
      } on ProcessException {
        // Non-fatal on systems without chmod.
      }
    }
  }

  /// Encrypts [plaintext] and returns an ASCII-safe envelope string.
  Future<String> seal(String plaintext) async {
    final key = await _key();
    final nonce = Uint8List.fromList(
      List<int>.generate(_nonceLength, (_) => Random.secure().nextInt(256)),
    );
    final data = Uint8List.fromList(utf8.encode(plaintext));
    final ciphertext = _xorKeystream(data, key, nonce);
    final tag = _tag(key, nonce, ciphertext);
    return _prefix +
        '${base64.encode(nonce)}.${base64.encode(ciphertext)}.${base64.encode(tag)}';
  }

  /// Reverses [seal]. Throws when the envelope is malformed or the tag fails.
  Future<String> open(String envelope) async {
    if (!envelope.startsWith(_prefix)) {
      throw const DevPilotException(
        'Unrecognised encrypted payload format.',
        code: 'devpilot.vault.format',
      );
    }
    final parts = envelope.substring(_prefix.length).split('.');
    if (parts.length != 3) {
      throw const DevPilotException(
        'The encrypted payload is malformed.',
        code: 'devpilot.vault.format',
      );
    }
    final nonce = base64.decode(parts[0]);
    final ciphertext = base64.decode(parts[1]);
    final expectedTag = base64.decode(parts[2]);
    final key = await _key();
    final actualTag = _tag(key, nonce, ciphertext);
    if (!_constantTimeEquals(expectedTag, actualTag)) {
      throw const DevPilotException(
        'The backup could not be decrypted: integrity check failed.',
        code: 'devpilot.vault.integrity',
      );
    }
    return utf8.decode(_xorKeystream(ciphertext, key, nonce));
  }

  Uint8List _xorKeystream(Uint8List input, Uint8List key, Uint8List nonce) {
    // SHA-256(key || nonce || counter) provides 32 bytes of keystream per block.
    final output = Uint8List(input.length);
    var counter = 0;
    var offset = 0;
    while (offset < input.length) {
      final blockInput = BytesBuilder(copy: false)
        ..add(key)
        ..add(nonce)
        ..add(_counterBytes(counter));
      final block = sha256.convert(blockInput.takeBytes()).bytes;
      final limit = min(block.length, input.length - offset);
      for (var i = 0; i < limit; i++) {
        output[offset + i] = input[offset + i] ^ block[i];
      }
      offset += limit;
      counter++;
    }
    return output;
  }

  Uint8List _tag(Uint8List key, Uint8List nonce, Uint8List ciphertext) {
    final mac = Hmac(sha256, key)
        .convert(<int>[...utf8.encode('devpilot.vault.v1'), ...nonce, ...ciphertext])
        .bytes;
    return Uint8List.fromList(mac);
  }

  Uint8List _counterBytes(int counter) =>
      Uint8List.fromList(<int>[counter >> 24 & 0xFF, counter >> 16 & 0xFF, counter >> 8 & 0xFF, counter & 0xFF]);

  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// Deletes the key file (used when resetting local secure storage).
  Future<void> destroyKey() async {
    _cachedKey = null;
    final file = File(keyFilePath);
    if (await file.exists()) await file.delete();
  }

  /// Resolves the default key location inside the DevPilot data directory.
  static String defaultKeyPath(String devPilotRoot) =>
      p.join(devPilotRoot, 'security', 'vault.key');
}
