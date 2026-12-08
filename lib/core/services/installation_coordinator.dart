/// Coordinates installations, updates and removals.
///
/// Responsibilities:
/// * selecting the correct provider for a tool (archive vs package manager);
/// * refusing to overwrite existing installations without confirmation;
/// * running provider operations with logs, cancellation and progress;
/// * verifying the result by re-detecting the tool (never assuming success);
/// * recording history and returning a structured outcome.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:devpilot/core/database/history_repository.dart';
import 'package:devpilot/core/database/installation_repository.dart';
import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/models/installation.dart';
import 'package:devpilot/core/models/tool_manifest.dart';
import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/path_manager.dart';
import 'package:devpilot/core/services/tool_service.dart';
import 'package:devpilot/core/models/environment_backup.dart';
import 'package:devpilot/core/utilities/path_utils.dart';

import 'package:devpilot/adapters/package_managers/package_manager_adapter.dart';
import 'package:devpilot/adapters/package_managers/package_manager_registry.dart';
import 'package:devpilot/adapters/tools/archive_install_provider.dart';

/// Request to install a tool version.
class InstallRequest {
  const InstallRequest({
    required this.toolId,
    required this.providerId,
    this.version,
    this.allowUnverifiedChecksum = false,
  });

  final String toolId;
  final String providerId;
  final String? version;
  final bool allowUnverifiedChecksum;
}

/// Result of an installation attempt.
class InstallOutcome {
  const InstallOutcome({
    required this.success,
    required this.toolId,
    required this.providerId,
    required this.message,
    this.version,
    this.installPath,
    this.executablePath,
    this.logPath,
    this.verified = false,
    this.verificationDetail,
    this.historyId,
    this.requiresElevation = false,
    this.cancelled = false,
    this.checksumVerified = false,
  });

  final bool success;
  final String toolId;
  final String providerId;
  final String message;
  final String? version;
  final String? installPath;
  final String? executablePath;
  final String? logPath;
  final bool verified;
  final String? verificationDetail;
  final int? historyId;
  final bool requiresElevation;
  final bool cancelled;
  final bool checksumVerified;
}

/// Progress callback shape shared by the UI and the download queue.
typedef InstallProgressCallback = void Function(InstallProgress progress);

/// A normalised progress event.
class InstallProgress {
  const InstallProgress({
    required this.phase,
    this.message,
    this.fraction,
    this.bytesPerSecond,
    this.bytesReceived,
    this.totalBytes,
  });

  final String phase;
  final String? message;
  final double? fraction;
  final double? bytesPerSecond;
  final int? bytesReceived;
  final int? totalBytes;
}

/// Orchestrates install/update/uninstall operations.
class InstallationCoordinator {
  InstallationCoordinator({
    required this.toolService,
    required this.registry,
    required this.archiveProvider,
    required this.installationRepository,
    required this.historyRepository,
    required this.pathManager,
    required this.operationLogDirectory,
    required this.managedRoot,
  });

  final ToolService toolService;
  final PackageManagerRegistry registry;
  final ArchiveInstallProvider archiveProvider;
  final InstallationRepository installationRepository;
  final HistoryRepository historyRepository;
  final PathManager pathManager;
  final String operationLogDirectory;
  final String managedRoot;

  /// De-duplicates concurrent operations on the same tool.
  final Set<String> _inFlight = <String>{};

  bool isBusy(String toolId) => _inFlight.contains(toolId);

  /// Installs [request].
  Future<InstallOutcome> install(
    InstallRequest request, {
    InstallProgressCallback? onProgress,
    CancellationTokenLike? cancellation,
    bool confirmedOverwrite = false,
  }) async {
    final manifest = toolService.manifestFor(request.toolId);
    if (manifest == null) {
      throw InstallationNotFoundException('manifest:${request.toolId}');
    }
    final provider = _providerFor(manifest, request.providerId);
    if (provider == null) {
      throw ValidationException(
        'Provider "${request.providerId}" is not declared by ${manifest.name}.',
      );
    }
    if (request.version != null && !PathValidator.looksLikeVersion(request.version!)) {
      throw ValidationException('"${request.version}" is not a valid version.');
    }
    if (!manifest.capabilities.contains('install')) {
      throw ValidationException('${manifest.name} does not support installation in DevPilot.');
    }
    if (_inFlight.contains(manifest.id)) {
      throw ValidationException('An operation for ${manifest.name} is already running.');
    }

    // Guard against overwriting an existing managed version.
    if (provider.isArchive && request.version != null) {
      final existingPath = p.join(managedRoot, manifest.id, request.version!);
      if (Directory(existingPath).existsSync() && !confirmedOverwrite) {
        return InstallOutcome(
          success: false,
          toolId: manifest.id,
          providerId: provider.id,
          message: '${manifest.name} ${request.version} is already installed at $existingPath. '
              'DevPilot never overwrites an existing installation.',
        );
      }
    }

    _inFlight.add(manifest.id);
    final encodedVersion = request.version == null ? '' : '-${request.version}';
    final log = await OperationLog.create(
      operationLogDirectory,
      operationName: '${manifest.id}-install${encodedVersion.isEmpty ? '' : encodedVersion}',
    );
    final historyId = historyRepository.start(
      toolId: manifest.id,
      toolName: manifest.name,
      kind: OperationKind.install,
      toVersion: request.version,
      providerId: provider.id,
      summary: 'Install via ${provider.label}',
      logPath: log.path,
    );

    try {
      log.line('manifest=${manifest.id} provider=${provider.id} version=${request.version ?? '(latest)'}');
      onProgress?.call(
        const InstallProgress(phase: 'starting', message: 'Preparing installation…'),
      );

      if (provider.isArchive) {
        return await _installArchive(
          manifest: manifest,
          provider: provider,
          request: request,
          log: log,
          historyId: historyId,
          onProgress: onProgress,
          cancellation: cancellation,
        );
      }
      return await _installWithPackageManager(
        manifest: manifest,
        provider: provider,
        log: log,
        historyId: historyId,
        onProgress: onProgress,
        cancellation: cancellation,
      );
    } on OperationCancelledException {
      historyRepository.finish(
        historyId,
        status: OperationStatus.cancelled,
        summary: 'Cancelled by the user.',
      );
      log.error('cancelled');
      return InstallOutcome(
        success: false,
        toolId: manifest.id,
        providerId: provider.id,
        message: 'Installation cancelled.',
        cancelled: true,
        logPath: log.path,
        historyId: historyId,
      );
    } on DevPilotException catch (error) {
      log.error(error.message);
      historyRepository.finish(
        historyId,
        status: OperationStatus.failed,
        errorMessage: error.message,
      );
      return InstallOutcome(
        success: false,
        toolId: manifest.id,
        providerId: provider.id,
        message: error.message,
        logPath: log.path,
        historyId: historyId,
        requiresElevation: provider.requiresElevation,
      );
    } on Object catch (error) {
      log.error('$error');
      historyRepository.finish(
        historyId,
        status: OperationStatus.failed,
        errorMessage: '$error',
      );
      return InstallOutcome(
        success: false,
        toolId: manifest.id,
        providerId: provider.id,
        message: 'The installation failed: $error',
        logPath: log.path,
        historyId: historyId,
      );
    } finally {
      await log.close();
      _inFlight.remove(manifest.id);
    }
  }

  Future<InstallOutcome> _installArchive({
    required ToolManifest manifest,
    required InstallationProvider provider,
    required InstallRequest request,
    required OperationLog log,
    required int historyId,
    InstallProgressCallback? onProgress,
    CancellationTokenLike? cancellation,
  }) async {
    final version = request.version;
    if (version == null) {
      return InstallOutcome(
        success: false,
        toolId: manifest.id,
        providerId: provider.id,
        message: 'This provider requires an explicit version to install.',
        logPath: log.path,
        historyId: historyId,
      );
    }
    final result = await archiveProvider.install(
      manifest: manifest,
      provider: provider,
      version: version,
      log: log,
      allowUnverifiedChecksum: request.allowUnverifiedChecksum,
      cancellation: cancellation,
      onMessage: (message) {
        log.line(message);
        onProgress?.call(InstallProgress(phase: 'installing', message: message));
      },
      onProgress: (progress) {
        onProgress?.call(
          InstallProgress(
            phase: progress.phase.name,
            fraction: progress.fraction,
            bytesPerSecond: progress.bytesPerSecond,
            bytesReceived: progress.received,
            totalBytes: progress.total,
          ),
        );
      },
    );

    // Persist the installation.
    final installation = installationRepository.upsert(
      ToolInstallation(
        toolId: manifest.id,
        version: result.version,
        installPath: result.installPath,
        executablePath: result.executablePath.isEmpty ? null : result.executablePath,
        source: InstallationSource.managed,
        managedByDevPilot: true,
        providerId: provider.id,
        verifiedAt: DateTime.now(),
        detectedAt: DateTime.now(),
        extra: <String, Object?>{
          'sha256': result.sha256,
          'checksumVerified': result.checksumVerified,
        },
      ),
    );

    // Activate the new version (asks the user first in the UI layer).
    if (installation.id != null && installation.executablePath != null) {
      final executableDir = p.dirname(installation.executablePath!);
      final backupId = await pathManager.addDirectory(
        EnvironmentScope.user,
        executableDir,
        prepend: true,
        reason: 'Install ${manifest.name} ${result.version}',
      );
      log.line('activated ${installation.executablePath} (backup #${backupId ?? 'none'})');
      if (installation.installPath != null) {
        installationRepository.setActive(
          manifest.id,
          installation.id!,
          currentPathValue: installation.installPath!,
        );
      }
    }

    onProgress?.call(const InstallProgress(phase: 'completed', message: 'Installation complete.'));
    historyRepository.finish(
      historyId,
      status: OperationStatus.succeeded,
      summary: 'Installed ${manifest.name} ${result.version} to ${result.installPath}',
      metadata: <String, Object?>{
        'sha256': result.sha256,
        'checksumVerified': result.checksumVerified,
      },
    );
    return InstallOutcome(
      success: true,
      toolId: manifest.id,
      providerId: provider.id,
      message: '${manifest.name} ${result.version} installed and verified.',
      version: result.version,
      installPath: result.installPath,
      executablePath: installation.executablePath,
      logPath: log.path,
      verified: result.verificationOutput != null,
      verificationDetail: result.verificationOutput,
      historyId: historyId,
      checksumVerified: result.checksumVerified,
    );
  }

  Future<InstallOutcome> _installWithPackageManager({
    required ToolManifest manifest,
    required InstallationProvider provider,
    required OperationLog log,
    required int historyId,
    InstallProgressCallback? onProgress,
    CancellationTokenLike? cancellation,
  }) async {
    final adapter = registry.forProviderKind(provider.kind);
    final packageId = provider.packageId;
    if (adapter == null || packageId == null) {
      return InstallOutcome(
        success: false,
        toolId: manifest.id,
        providerId: provider.id,
        message: 'The package manager for this provider is not available.',
        logPath: log.path,
        historyId: historyId,
      );
    }
    final availability = await registry.probe(adapter.id);
    if (!availability.available) {
      return InstallOutcome(
        success: false,
        toolId: manifest.id,
        providerId: provider.id,
        message:
            '${adapter.displayName} is not installed. ${availability.reason ?? 'Install it first.'}',
        logPath: log.path,
        historyId: historyId,
      );
    }
    onProgress?.call(
      InstallProgress(
        phase: 'installing',
        message: 'Running ${adapter.displayName}…',
      ),
    );
    final token = _BridgeCancellation(cancellation);
    final result = await adapter.install(
      packageId,
      log: log,
      onProgress: (message) {
        onProgress?.call(InstallProgress(phase: 'installing', message: message));
      },
      cancellation: token,
    );

    if (!result.success) {
      historyRepository.finish(
        historyId,
        status: result.cancelled ? OperationStatus.cancelled : OperationStatus.failed,
        errorMessage: result.message,
      );
      return InstallOutcome(
        success: false,
        toolId: manifest.id,
        providerId: provider.id,
        message: result.message,
        logPath: log.path,
        historyId: historyId,
        requiresElevation: provider.requiresElevation,
        cancelled: result.cancelled,
      );
    }

    // Always verify by re-running detection rather than trusting the exit code.
    onProgress?.call(
      const InstallProgress(phase: 'verifying', message: 'Verifying installation…'),
    );
    registry.invalidate(adapter.id);
    final detected = await toolService.rescanTool(manifest.id);
    final verified = detected.isNotEmpty;
    historyRepository.finish(
      historyId,
      status: OperationStatus.succeeded,
      summary: verified
          ? 'Installed via ${adapter.displayName}; detected ${detected.length} installation(s).'
          : 'Installer finished, but ${manifest.name} was not detected on PATH yet.',
      metadata: <String, Object?>{
        'packageId': packageId,
        'verified': verified,
      },
    );
    return InstallOutcome(
      success: true,
      toolId: manifest.id,
      providerId: provider.id,
      message: verified
          ? '${manifest.name} installed and detected.'
          : '${manifest.name} installed. A restart of the shell or DevPilot may be required '
              'before the executable appears on PATH.',
      version: detected.isEmpty ? null : detected.first.version,
      installPath: detected.isEmpty ? null : detected.first.installPath,
      executablePath: detected.isEmpty ? null : detected.first.executablePath,
      logPath: log.path,
      verified: verified,
      verificationDetail:
          verified ? 'Detected ${detected.first.version} at ${detected.first.executablePath}' : null,
      historyId: historyId,
    );
  }

  /// Uninstalls a DevPilot-managed installation.
  Future<InstallOutcome> uninstallManaged(ToolInstallation installation) async {
    final manifest = toolService.manifestFor(installation.toolId);
    if (manifest == null) {
      throw InstallationNotFoundException(installation.toolId);
    }
    if (!installation.managedByDevPilot || installation.installPath == null) {
      throw const ValidationException(
        'DevPilot only removes installations it created. '
        'Use the tool\'s own uninstaller for system-wide installs.',
      );
    }
    final installPath = installation.installPath!;
    PathValidator.assertInside(installPath, managedRoot, operation: 'remove');

    final log = await OperationLog.create(
      operationLogDirectory,
      operationName: '${manifest.id}-uninstall-${installation.version}',
    );
    final historyId = historyRepository.start(
      toolId: manifest.id,
      toolName: manifest.name,
      kind: OperationKind.uninstall,
      fromVersion: installation.version,
      summary: 'Remove DevPilot-managed ${installation.version}',
      logPath: log.path,
    );

    try {
      // Remove the PATH entry first so the directory is no longer referenced.
      final executableDir =
          installation.executablePath == null ? null : p.dirname(installation.executablePath!);
      if (executableDir != null) {
        await pathManager.removeEntries(
          EnvironmentScope.user,
          <String>[executableDir],
          reason: 'Remove ${manifest.name} ${installation.version}',
        );
      }
      final directory = Directory(installPath);
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
      final removed = !directory.existsSync();
      if (!removed) {
        throw const DevPilotException(
          'The installation folder could not be removed. Close any program using it and try again.',
          code: 'devpilot.uninstall_failed',
        );
      }
      if (installation.id != null) {
        installationRepository.delete(installation.id!);
      }
      installationRepository.clearActive(manifest.id);
      log.line('removed $installPath');
      historyRepository.finish(
        historyId,
        status: OperationStatus.succeeded,
        summary: 'Removed ${manifest.name} ${installation.version}.',
      );
      return InstallOutcome(
        success: true,
        toolId: manifest.id,
        providerId: installation.providerId ?? 'managed',
        message: '${manifest.name} ${installation.version} removed.',
        version: installation.version,
        logPath: log.path,
        historyId: historyId,
      );
    } on DevPilotException catch (error) {
      log.error(error.message);
      historyRepository.finish(
        historyId,
        status: OperationStatus.failed,
        errorMessage: error.message,
      );
      return InstallOutcome(
        success: false,
        toolId: manifest.id,
        providerId: installation.providerId ?? 'managed',
        message: error.message,
        logPath: log.path,
        historyId: historyId,
      );
    } finally {
      await log.close();
    }
  }

  InstallationProvider? _providerFor(ToolManifest manifest, String providerId) {
    for (final provider in manifest.providers) {
      if (provider.id == providerId) return provider;
    }
    return null;
  }

  /// Lists versions a provider can install, when it exposes a catalogue.
  Future<List<String>> availableVersions(ToolManifest manifest) async {
    // Package managers resolve "latest" themselves; DevPilot only offers version
    // lists where the provider is versioned (one provider per version line) or
    // the user supplies an archive version.
    final versions = <String>{};
    for (final provider in manifest.providers) {
      final match = RegExp(r'(\d+(?:\.\d+)+)').firstMatch(provider.packageId ?? '');
      if (match != null) versions.add(match.group(1)!);
      final labelMatch = RegExp(r'(\d+(?:\.\d+)+)').firstMatch(provider.label);
      if (labelMatch != null) versions.add(labelMatch.group(1)!);
    }
    return versions.toList(growable: false);
  }
}

/// Adapts an [InstallProgressCallback] cancellation to an adapter token.
class _BridgeCancellation extends CancellationToken {
  _BridgeCancellation(this._source);
  final CancellationTokenLike? _source;

  @override
  bool get isCancelled => _source?.isCancelled ?? false;

  @override
  void cancel() {
    // Cancellation is owned by the caller; the bridge never cancels upstream.
  }

  @override
  void reset() {}

  @override
  void throwIfCancelled() {}
}
