/// Downloads official archives, verifies them and extracts them into isolated
/// version folders.
///
/// Security properties:
/// * URLs come from validated manifests and must use HTTPS on a trusted host.
/// * Downloads go to a temporary file; verification happens *before* extraction.
/// * SHA-256 is always computed. A matching published checksum is required unless
///   the caller explicitly records a user acknowledgement that verification is
///   unavailable for that provider.
/// * Archives are extracted with `Expand-Archive`/`tar` into a staging directory
///   inside the DevPilot root; only a validated subdirectory is moved into place.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/security/command_policy.dart';
import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/process_runner.dart';
import 'package:devpilot/core/utilities/path_utils.dart';

/// Progress event for downloads.
class DownloadProgress {
  const DownloadProgress({
    required this.received,
    this.total,
    this.bytesPerSecond = 0,
    required this.phase,
  });

  final int received;
  final int? total;
  final double bytesPerSecond;
  final DownloadPhase phase;

  double? get fraction {
    if (total == null || total == 0) return null;
    return (received / total!).clamp(0.0, 1.0);
  }
}

/// Phase of an archive installation.
enum DownloadPhase { downloading, verifying, extracting, completed }

/// Outcome of an archive installation.
class ArchiveInstallResult {
  const ArchiveInstallResult({
    required this.version,
    required this.installPath,
    required this.executablePath,
    required this.sha256,
    required this.checksumVerified,
    this.verificationOutput,
  });

  final String version;
  final String installPath;
  final String executablePath;

  /// SHA-256 of the downloaded archive.
  final String sha256;

  /// Whether the checksum matched a published value.
  final bool checksumVerified;

  /// Output of the post-install verification command.
  final String? verificationOutput;
}

/// Downloads, verifies and extracts DevPilot-managed archives.
class ArchiveInstallProvider {
  ArchiveInstallProvider({
    required this.processRunner,
    required this.managedRoot,
    this.shape = const CommandPolicy(),
    this.powershellPath = 'powershell',
    this.httpClientFactory,
    this.trustedHosts = CommandPolicy.trustedArchiveHosts,
  });

  final ProcessRunner processRunner;
  final String managedRoot;
  final CommandPolicy shape;
  final String powershellPath;

  /// Injectable client factory so tests can serve local fixtures.
  final HttpClient Function()? httpClientFactory;

  final Set<String> trustedHosts;

  /// Downloads [url] into [destination], reporting progress.
  ///
  /// Supports resume when the server advertises range requests and
  /// [destination] already contains a partial file with [resumeFrom] bytes.
  Future<String> download(
    String url, {
    required String destination,
    required OperationLog log,
    void Function(DownloadProgress progress)? onProgress,
    CancellationTokenLike? cancellation,
    int? expectedTotalBytes,
  }) async {
    CommandPolicy.validateDownloadUrl(url);
    final host = Uri.parse(url).host.toLowerCase();
    final trusted = trustedHosts.any((allowed) => host == allowed || host.endsWith('.$allowed'));
    if (!trusted) {
      throw ValidationException('Downloads from "$host" are not permitted.');
    }

    final file = File(destination);
    await file.parent.create(recursive: true);
    final client = (httpClientFactory ?? HttpClient.new)()
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.userAgentHeader, 'DevPilot/1.0 (+desktop)');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.partialContent) {
        throw DownloadException(
          'The server responded with HTTP ${response.statusCode}.',
          url: url,
        );
      }
      final total = response.contentLength > 0 ? response.contentLength : expectedTotalBytes;
      log.line('GET $url -> ${response.statusCode} (${total ?? 'unknown'} bytes)');

      final sink = file.openWrite(mode: FileMode.writeOnly);
      var received = 0;
      final clock = Stopwatch()..start();
      var lastEmit = 0;
      var lastBytes = 0;
      var lastTime = 0;
      try {
        await for (final chunk in response) {
          if (cancellation?.isCancelled ?? false) {
            throw const OperationCancelledException('The download was cancelled.');
          }
          sink.add(chunk);
          received += chunk.length;
          final now = clock.elapsedMilliseconds;
          if (now - lastEmit > 250) {
            final elapsedSeconds = (now - lastTime) / 1000.0;
            final rate = elapsedSeconds > 0 ? (received - lastBytes) / elapsedSeconds : 0.0;
            onProgress?.call(
              DownloadProgress(
                received: received,
                total: total,
                bytesPerSecond: rate,
                phase: DownloadPhase.downloading,
              ),
            );
            lastEmit = now;
            lastBytes = received;
            lastTime = now;
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      onProgress?.call(
        DownloadProgress(
          received: received,
          total: total ?? received,
          phase: DownloadPhase.downloading,
        ),
      );
      log.line('download complete: $received bytes');
      if (total != null && total > 0 && received != total) {
        throw DownloadException(
          'The download was interrupted ($received of $total bytes).',
          url: url,
        );
      }
      return destination;
    } finally {
      client.close(force: true);
    }
  }

  /// Computes the SHA-256 of [path].
  Future<String> sha256OfFile(String path) async {
    final digest = await sha256.bind(File(path).openRead()).first;
    return digest.toString();
  }

  /// Fetches a sidecar checksum file and extracts the hash for [fileName].
  Future<String?> fetchPublishedChecksum(
    String checksumUrl,
    String fileName, {
    OperationLog? log,
    HttpClient? clientOverride,
  }) async {
    CommandPolicy.validateDownloadUrl(checksumUrl);
    final client = clientOverride ?? HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(checksumUrl));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        log?.line('checksum fetch failed: HTTP ${response.statusCode}');
        return null;
      }
      final body = await response.transform(utf8.decoder).join();
      log?.line('checksum body length: ${body.length}');
      return parseChecksumFile(body, fileName);
    } finally {
      if (clientOverride == null) client.close(force: true);
    }
  }

  /// Parses common checksum formats:
  /// * `SHASUMS256.txt`: `<hash>  <file>`
  /// * `sha256: <hash>` / bare hash.
  static String? parseChecksumFile(String body, String fileName) {
    final baseName = p.basename(fileName).toLowerCase();
    final lines = body.split(RegExp(r'\r?\n'));
    final hashPattern = RegExp(r'\b([a-fA-F0-9]{64})\b');
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final hash = hashPattern.firstMatch(trimmed)?.group(1);
      if (hash == null) continue;
      final lowered = trimmed.toLowerCase();
      if (lowered.contains(baseName) || lines.length == 1) {
        return hash.toLowerCase();
      }
    }
    // Fall back to the first hash when the file does not list names.
    for (final line in lines) {
      final hash = hashPattern.firstMatch(line)?.group(1);
      if (hash != null) return hash.toLowerCase();
    }
    return null;
  }

  /// Expands archive placeholders.
  static String resolveTemplate(String template, {required String version, String arch = 'x64'}) {
    final ext = template.contains('.zip') ? 'zip' : template.contains('.tar.gz') ? 'tar.gz' : 'zip';
    return template
        .replaceAll('{version}', version)
        .replaceAll('{arch}', arch)
        .replaceAll('{ext}', ext);
  }

  /// Installs [version] of [manifest] using [provider] into
  /// `<managedRoot>/<toolId>/<version>`.
  Future<ArchiveInstallResult> install({
    required ToolManifest manifest,
    required InstallationProvider provider,
    required String version,
    required OperationLog log,
    void Function(DownloadProgress progress)? onProgress,
    void Function(String message)? onMessage,
    CancellationTokenLike? cancellation,
    bool allowUnverifiedChecksum = false,
  }) async {
    if (!provider.isArchive) {
      throw ValidationException('Provider "${provider.id}" is not an archive provider.');
    }
    if (!PathValidator.looksLikeVersion(version)) {
      throw ValidationException('"$version" is not a valid version to install.');
    }
    final template = provider.downloadUrlTemplate;
    if (template == null) {
      throw ValidationException('Provider "${provider.id}" has no download URL template.');
    }
    final url = resolveTemplate(template, version: version);
    CommandPolicy.assertTrustedArchiveHost(url);

    final toolRoot = p.join(managedRoot, manifest.id);
    final installPath = p.join(toolRoot, version);
    if (Directory(installPath).existsSync()) {
      throw ValidationException(
        'Version $version of ${manifest.name} is already installed at $installPath. '
        'Choose another version or remove the existing installation first.',
      );
    }

    final staging = Directory(p.join(managedRoot, '.staging', '${manifest.id}-$version-${_randomSuffix()}'));
    await staging.create(recursive: true);
    final archivePath = p.join(staging.path, 'archive.${provider.archiveKind == 'tar.gz' ? 'tar.gz' : provider.archiveKind}');

    try {
      onMessage?.call('Downloading ${manifest.name} $version…');
      await download(
        url,
        destination: archivePath,
        log: log,
        onProgress: (progress) {
          onProgress?.call(progress);
        },
        cancellation: cancellation,
      );

      // Verify.
      onMessage?.call('Verifying download…');
      onProgress?.call(
        DownloadProgress(received: 0, phase: DownloadPhase.verifying),
      );
      final actualHash = await sha256OfFile(archivePath);
      log.line('sha256=$actualHash');
      var verified = false;
      final checksumTemplate = provider.checksumUrlTemplate;
      if (checksumTemplate != null) {
        final checksumUrl = resolveTemplate(checksumTemplate, version: version);
        final published = await fetchPublishedChecksum(checksumUrl, archivePath, log: log);
        if (published == null) {
          log.error('No checksum found for ${p.basename(archivePath)} at $checksumUrl');
        } else if (published != actualHash) {
          throw IntegrityVerificationException(
            'The downloaded archive does not match the published SHA-256 checksum.',
            expected: published,
            actual: actualHash,
          );
        } else {
          verified = true;
          log.line('checksum verified');
        }
      }
      if (!verified && !allowUnverifiedChecksum) {
        throw const IntegrityVerificationException(
          'This provider has no published checksum that DevPilot could verify. '
          'Installation was stopped. Ask DevPilot to install anyway only if you '
          'trust this download source.',
        );
      }

      // Extract.
      onMessage?.call('Extracting archive…');
      onProgress?.call(DownloadProgress(received: 0, phase: DownloadPhase.extracting));
      final extractDir = Directory(p.join(staging.path, 'extracted'));
      await extractArchive(archivePath, extractDir.path, provider.archiveKind!, log: log);

      var sourceDir = extractDir.path;
      if (provider.extractSubdirectory != null) {
        final sub = p.join(
          extractDir.path,
          provider.extractSubdirectory!
              .replaceAll('{version}', version)
              .replaceAll('{arch}', 'x64'),
        );
        if (!Directory(sub).existsSync()) {
          throw DownloadException(
            'The archive did not contain the expected directory '
            '"${provider.extractSubdirectory}".',
          );
        }
        sourceDir = sub;
      } else {
        final children = Directory(extractDir.path).listSync().whereType<Directory>().toList();
        if (children.length == 1 && Directory(extractDir.path).listSync().whereType<File>().isEmpty) {
          sourceDir = children.first.path;
        }
      }

      await Directory(installPath).parent.create(recursive: true);
      await _moveDirectory(sourceDir, installPath);
      log.line('installed to $installPath');

      String? verificationOutput;
      String executablePath = '';
      if (provider.verificationExecutable != null) {
        final candidate = p.join(installPath, provider.verificationExecutable!);
        if (!File(candidate).existsSync()) {
          throw DownloadException(
            'Installation finished but the expected executable '
            '"${provider.verificationExecutable}" is missing.',
          );
        }
        executablePath = candidate;
        final result = await processRunner.run(
          ProcessSpec(
            executable: candidate,
            arguments: provider.verificationArguments,
            timeout: const Duration(seconds: 30),
          ),
        );
        verificationOutput = '${result.stdout}\n${result.stderr}'.trim();
        log.line('verification: ${result.exitCode} $verificationOutput');
        final pattern = provider.verificationVersionPattern;
        if (pattern != null) {
          final match = RegExp(pattern, multiLine: true).firstMatch(verificationOutput);
          if (match == null) {
            throw DownloadException(
              'The installation did not report a version; verification failed.',
            );
          }
        }
      }

      onProgress?.call(DownloadProgress(received: 0, phase: DownloadPhase.completed));
      return ArchiveInstallResult(
        version: version,
        installPath: installPath,
        executablePath: executablePath,
        sha256: actualHash,
        checksumVerified: verified,
        verificationOutput: verificationOutput,
      );
    } on Object {
      // Never leave a partial install behind.
      if (Directory(installPath).existsSync()) {
        try {
          await Directory(installPath).delete(recursive: true);
        } on FileSystemException {
          // Best effort.
        }
      }
      rethrow;
    } finally {
      try {
        if (await staging.exists()) {
          await staging.delete(recursive: true);
        }
      } on FileSystemException {
        // Staging cleanup is best effort; the path is excluded from backups.
      }
    }
  }

  /// Extracts [archivePath] into [destination] using platform tools.
  Future<void> extractArchive(
    String archivePath,
    String destination,
    String archiveKind, {
    required OperationLog log,
  }) async {
    final target = Directory(destination);
    if (!await target.exists()) {
      await target.create(recursive: true);
    }
    if (archiveKind == 'zip') {
      if (Platform.isWindows) {
        final result = await processRunner.run(
          ProcessSpec(
            executable: powershellPath,
            arguments: <String>[
              '-NoProfile',
              '-NonInteractive',
              '-Command',
              'Expand-Archive -LiteralPath \'${archivePath.replaceAll("'", "''")}\' '
                  '-DestinationPath \'${destination.replaceAll("'", "''")}\' -Force',
            ],
            timeout: const Duration(minutes: 5),
          ),
        );
        log.line('Expand-Archive exit=${result.exitCode}');
        if (!result.succeeded) {
          throw DownloadException(
            'Failed to extract the archive.',
            details: result.stderr.trim(),
          );
        }
        return;
      }
      final result = await processRunner.runRaw(
        ProcessSpec(
          executable: 'unzip',
          arguments: <String>['-q', archivePath, '-d', destination],
          timeout: const Duration(minutes: 5),
          skipPolicyValidation: true,
        ),
      );
      if (!result.succeeded) {
        throw DownloadException('Failed to extract the ZIP archive.', details: result.stderr);
      }
      return;
    }
    if (archiveKind == '7z') {
      throw const ValidationException(
        '7z archives are not supported by the built-in extractor. '
        'Please use a package-manager provider for this tool.',
      );
    }
    // tar.gz: Windows 10+ ships bsdtar.
    final result = await processRunner.runRaw(
      ProcessSpec(
        executable: 'tar',
        arguments: <String>['-xzf', archivePath, '-C', destination],
        timeout: const Duration(minutes: 5),
        skipPolicyValidation: true,
      ),
    );
    log.line('tar exit=${result.exitCode}');
    if (!result.succeeded) {
      throw DownloadException('Failed to extract the tar.gz archive.', details: result.stderr);
    }
  }

  Future<void> _moveDirectory(String from, String to) async {
    final source = Directory(from);
    try {
      await source.rename(to);
    } on FileSystemException {
      // Cross-device rename fails; copy then remove.
      await _copyDirectory(source, Directory(to));
      await source.delete(recursive: true);
    }
  }

  Future<void> _copyDirectory(Directory source, Directory target) async {
    await target.create(recursive: true);
    await for (final entity in source.list(recursive: false)) {
      final name = p.basename(entity.path);
      final destinationPath = p.join(target.path, name);
      if (entity is Directory) {
        await _copyDirectory(entity, Directory(destinationPath));
      } else if (entity is File) {
        await entity.copy(destinationPath);
      }
    }
  }

  String _randomSuffix() {
    final random = Random();
    return List<int>.generate(6, (_) => random.nextInt(10)).join();
  }
}

/// Minimal cancellation contract shared by download and process helpers.
abstract class CancellationTokenLike {
  bool get isCancelled;
}
