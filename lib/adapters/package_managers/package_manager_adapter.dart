/// Interface and shared plumbing for package-manager adapters.
///
/// Each adapter wraps one manager (winget, Chocolatey, Scoop, npm, ...). All
/// operations stream output into an [OperationLog], return a structured
/// [ProviderOperationResult], and never report success without an explicit
/// verification step performed by the caller.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:devpilot/core/exceptions/devpilot_exception.dart';
import 'package:devpilot/core/security/command_policy.dart';
import 'package:devpilot/core/services/console_log.dart';
import 'package:devpilot/core/services/process_runner.dart';

/// Outcome of a provider operation.
class ProviderOperationResult {
  const ProviderOperationResult({
    required this.providerId,
    required this.success,
    required this.message,
    this.exitCode,
    this.logPath,
    this.stdout,
    this.stderr,
    this.cancelled = false,
    this.requiresVerification = true,
    this.timedOut = false,
  });

  final String providerId;
  final bool success;
  final String message;
  final int? exitCode;
  final String? logPath;
  final String? stdout;
  final String? stderr;
  final bool cancelled;
  final bool requiresVerification;
  final bool timedOut;

  static ProviderOperationResult failure(
    String providerId,
    String message, {
    int? exitCode,
    String? logPath,
    String? stderr,
    bool cancelled = false,
    bool timedOut = false,
  }) =>
      ProviderOperationResult(
        providerId: providerId,
        success: false,
        message: message,
        exitCode: exitCode,
        logPath: logPath,
        stderr: stderr,
        cancelled: cancelled,
        timedOut: timedOut,
      );
}

/// Availability of a package manager on this machine.
class PackageManagerAvailability {
  const PackageManagerAvailability({
    required this.id,
    required this.name,
    required this.available,
    this.version,
    this.executablePath,
    this.reason,
    this.requiresElevation = false,
    this.platformSupported = true,
  });

  final String id;
  final String name;
  final bool available;
  final String? version;
  final String? executablePath;
  final String? reason;
  final bool requiresElevation;
  final bool platformSupported;

  /// Merge a later probe into this availability (idempotent for success).
  PackageManagerAvailability merge(PackageManagerAvailability other) {
    if (available) return this;
    return other;
  }
}

/// Base adapter with availability probing and command helpers.
abstract class PackageManagerAdapter {
  PackageManagerAdapter({
    required this.processRunner,
    this.policy = const CommandPolicy(),
  });

  final ProcessRunner processRunner;

  /// Enforced on every spawn, independently of [ProcessRunner]. Package ids and
  /// versions come from manifests and user input, so the adapter validates the
  /// final argument vector before any process starts.
  final CommandPolicy policy;

  /// Returns a policy-rejection result instead of spawning an unsafe command.
  ProviderOperationResult? _rejectUnsafe(String executable, List<String> arguments) {
    try {
      policy.validateExecutable(executable);
      policy.validateArguments(arguments);
      return null;
    } on DevPilotException catch (error) {
      return ProviderOperationResult.failure(
        id,
        'The command was rejected by the DevPilot execution policy: ${error.message}',
      );
    }
  }

  /// Stable id, e.g. `winget`.
  String get id;

  /// Display name.
  String get displayName;

  /// Executable name used for probing.
  String get executableName;

  /// Arguments that print the version.
  List<String> get versionArguments;

  /// RegExp extracting the version from the probe output.
  String? get versionPattern;

  /// Whether the manager is meaningful on the current platform.
  bool get platformSupported;

  /// Whether install operations typically need elevation.
  bool get typicallyRequiresElevation;

  /// Extra operations the adapter can perform beyond install/uninstall.
  Set<String> get supportedOperations =>
      <String>{'install', 'uninstall', 'update', 'list', 'search'};

  /// File extension of the executable on Windows (`.exe`, `.cmd`, `.bat`).
  List<String> get executableCandidates => <String>[
        executableName,
        if (Platform.isWindows) ...<String>[
          '$executableName.exe',
          '$executableName.cmd',
          '$executableName.bat',
        ],
      ];

  /// Probes the manager without modifying anything.
  Future<PackageManagerAvailability> probe() async {
    if (!platformSupported) {
      return PackageManagerAvailability(
        id: id,
        name: displayName,
        available: false,
        reason: 'Not supported on this platform.',
        platformSupported: false,
        requiresElevation: typicallyRequiresElevation,
      );
    }
    String? resolved;
    for (final candidate in executableCandidates) {
      resolved = await processRunner.which(candidate);
      if (resolved != null) break;
    }
    if (resolved == null) {
      return PackageManagerAvailability(
        id: id,
        name: displayName,
        available: false,
        reason: '$executableName was not found on PATH.',
        requiresElevation: typicallyRequiresElevation,
      );
    }
    String? version;
    try {
      final result = await processRunner.run(
        ProcessSpec(
          executable: resolved,
          arguments: versionArguments,
          timeout: const Duration(seconds: 20),
        ),
      );
      version = extractVersion('${result.stdout}\n${result.stderr}', versionPattern);
    } on Object {
      version = null;
    }
    return PackageManagerAvailability(
      id: id,
      name: displayName,
      available: true,
      version: version,
      executablePath: resolved,
      requiresElevation: typicallyRequiresElevation,
    );
  }

  /// Extracts a version using [pattern] or a generic semver fallback.
  String? extractVersion(String output, String? pattern) {
    if (pattern != null) {
      final match = RegExp(pattern, caseSensitive: false).firstMatch(output);
      if (match != null) {
        final group = match.groupCount >= 1 ? match.group(1) : match.group(0);
        if (group != null && group.trim().isNotEmpty) return group.trim();
      }
    }
    final fallback = RegExp(r'\b(\d+\.\d+(?:\.\d+)?)\b').firstMatch(output);
    return fallback?.group(1);
  }

  /// Installs [packageId].
  Future<ProviderOperationResult> install(
    String packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  });

  /// Removes [packageId].
  Future<ProviderOperationResult> uninstall(
    String packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  });

  /// Upgrades [packageId] (or every package when `null`).
  Future<ProviderOperationResult> upgrade(
    String? packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  });

  /// Lists installed packages the manager knows about.
  Future<List<PackageRecord>> listInstalled({Duration? timeout});

  /// Searches the repository.
  Future<List<PackageRecord>> search(String query, {Duration? timeout});

  /// Builds the argument vector for installation.
  List<String> installArguments(String packageId);

  /// Builds the argument vector for uninstallation.
  List<String> uninstallArguments(String packageId);

  /// Builds the argument vector for upgrade.
  List<String> upgradeArguments(String? packageId);

  /// Runs a command streaming output to [log].
  Future<ProviderOperationResult> _execute(
    String executable,
    List<String> arguments,
    OperationLog log, {
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
    Duration timeout = const Duration(minutes: 20),
  }) async {
    final rejection = _rejectUnsafe(executable, arguments);
    if (rejection != null) {
      log.error(rejection.message);
      onProgress?.call(rejection.message);
      return rejection;
    }

    final started = DateTime.now();
    log.line('exec $executable ${arguments.join(' ')}');
    onProgress?.call('Starting $displayName…');

    Process? process;
    try {
      process = await Process.start(
        executable,
        arguments,
        runInShell: false,
        includeParentEnvironment: true,
      );
    } on ProcessException catch (error) {
      log.error(error.message);
      return ProviderOperationResult.failure(
        id,
        'Could not start $displayName: ${error.message}',
        logPath: log.path,
        stderr: error.message,
      );
    }

    final completed = Completer<int>();
    final stdoutSub = process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
      (line) {
        log.stdout(line);
        onProgress?.call(line);
      },
    );
    final stderrSub = process.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen(
      (line) {
        log.stderr(line);
        onProgress?.call(line);
      },
    );
    unawaited(process.exitCode.then(completed.complete));

    Timer? timeoutTimer;
    var timedOut = false;
    timeoutTimer = Timer(timeout, () {
      timedOut = true;
      log.error('Timed out after ${timeout.inMinutes} minutes; terminating.');
      unawaited(terminateProcess(process!));
      if (!completed.isCompleted) completed.complete(-1);
    });

    int? exitCode;
    var cancelled = false;
    while (exitCode == null) {
      if (cancellation?.isCancelled ?? false) {
        cancelled = true;
        log.error('Cancelled by the user.');
        await terminateProcess(process);
        exitCode = -1;
        break;
      }
      try {
        exitCode = await completed.future.timeout(const Duration(milliseconds: 400));
      } on TimeoutException {
        continue;
      }
    }
    timeoutTimer.cancel();
    await stdoutSub.cancel();
    await stderrSub.cancel();

    final elapsed = DateTime.now().difference(started);
    final success = exitCode == 0 && !timedOut && !cancelled;
    log.line(
      'exit=$exitCode elapsed=${elapsed.inSeconds}s '
      'result=${success ? 'success' : 'failure'}',
    );
    onProgress?.call(success ? 'Finished.' : 'Finished with errors (exit $exitCode).');

    return ProviderOperationResult(
      providerId: id,
      success: success,
      message: success
          ? '$displayName completed successfully.'
          : timedOut
              ? '$displayName timed out.'
              : cancelled
                  ? 'Cancelled by the user.'
                  : '$displayName failed with exit code $exitCode.',
      exitCode: exitCode,
      logPath: log.path,
      cancelled: cancelled,
      timedOut: timedOut,
    );
  }

  /// Runs `install` for [packageId] using the subclass argument builder.
  Future<ProviderOperationResult> runInstall(
    String packageId,
    OperationLog log, {
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      _execute(
        executableName,
        installArguments(packageId),
        log,
        onProgress: onProgress,
        cancellation: cancellation,
      );

  /// Runs `uninstall` for [packageId].
  Future<ProviderOperationResult> runUninstall(
    String packageId,
    OperationLog log, {
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      _execute(
        executableName,
        uninstallArguments(packageId),
        log,
        onProgress: onProgress,
        cancellation: cancellation,
      );

  /// Runs `upgrade`.
  Future<ProviderOperationResult> runUpgrade(
    String? packageId,
    OperationLog log, {
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  }) =>
      _execute(
        executableName,
        upgradeArguments(packageId),
        log,
        onProgress: onProgress,
        cancellation: cancellation,
      );

  /// Runs a read-only command and returns the captured output.
  Future<ProcessResultData> runReadOnly(
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 60),
  }) =>
      processRunner.run(
        ProcessSpec(
          executable: executableName,
          arguments: arguments,
          timeout: timeout,
        ),
      );

  /// Terminates an installer process tree cross-platform.
  static Future<void> terminateProcess(Process process) async {
    try {
      if (Platform.isWindows) {
        await Process.run('taskkill', <String>['/PID', '${process.pid}', '/T', '/F']);
      } else {
        process.kill(ProcessSignal.sigterm);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        process.kill(ProcessSignal.sigkill);
      }
    } on ProcessException {
      // Already exited.
    }
  }
}

/// A package row returned by list/search operations.
class PackageRecord {
  const PackageRecord({
    required this.name,
    this.id,
    this.version,
    this.availableVersion,
    this.source,
    this.isInstalled = true,
  });

  final String name;
  final String? id;
  final String? version;
  final String? availableVersion;
  final String? source;
  final bool isInstalled;
}

/// Minimal cancellation contract shared by download and process helpers.
///
/// Lives here (not in an adapter) so services and the queue can accept either
/// this concrete token or their own implementation.
abstract class CancellationTokenLike {
  bool get isCancelled;
}

/// Cooperative cancellation flag.
class CancellationToken implements CancellationTokenLike {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void reset() => _cancelled = false;

  void throwIfCancelled() {
    if (_cancelled) {
      throw const OperationCancelledException();
    }
  }
}

/// Adapter factory contract used by the registry.
abstract class PackageManagerFactory {
  PackageManagerAdapter create(ProcessRunner runner);
}
