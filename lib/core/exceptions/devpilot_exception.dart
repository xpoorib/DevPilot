/// Core exception hierarchy for DevPilot.
///
/// Every failure that crosses a layer boundary is expressed as a
/// [DevPilotException] so the UI can present an actionable, localised message
/// without leaking stack traces or secrets into the interface.
library;

/// Base class for all application-defined errors.
class DevPilotException implements Exception {
  const DevPilotException(
    this.message, {
    this.code = 'devpilot.error',
    this.details,
    this.cause,
  });

  /// Human readable message that is safe to show in the UI.
  final String message;

  /// Stable machine-readable code used for logging and diagnostics.
  final String code;

  /// Optional technical context (never include secrets such as tokens here).
  final String? details;

  /// Optional originating error.
  final Object? cause;

  @override
  String toString() {
    final buffer = StringBuffer('$runtimeType($code): $message');
    if (details != null && details!.isNotEmpty) {
      buffer.write('\n  details: $details');
    }
    if (cause != null) {
      buffer.write('\n  cause: $cause');
    }
    return buffer.toString();
  }
}

/// The requested platform does not support the operation.
class UnsupportedPlatformException extends DevPilotException {
  const UnsupportedPlatformException(String operation)
      : super(
          'This operation is not available on the current platform: $operation',
          code: 'devpilot.unsupported_platform',
        );
}

/// A validation rule rejected the supplied value before it reached the system.
class ValidationException extends DevPilotException {
  const ValidationException(super.message, {super.details})
      : super(code: 'devpilot.validation');
}

/// A filesystem path was missing, malformed or outside the allowed roots.
class PathValidationException extends DevPilotException {
  const PathValidationException(super.message, {super.details})
      : super(code: 'devpilot.path_validation');
}

/// A managed tool or installation could not be found in the database or disk.
class InstallationNotFoundException extends DevPilotException {
  const InstallationNotFoundException(String id)
      : super(
          'No installation is recorded for "$id".',
          code: 'devpilot.installation_not_found',
        );
}

/// The requested operation needs elevation the process does not have.
class PermissionDeniedException extends DevPilotException {
  const PermissionDeniedException(super.message, {super.details})
      : super(code: 'devpilot.permission_denied');
}

/// An external process failed, timed out or produced unusable output.
class ProcessExecutionException extends DevPilotException {
  const ProcessExecutionException(
    super.message, {
    this.exitCode,
    this.stdout,
    this.stderr,
    this.timedOut = false,
    super.details,
    super.cause,
  }) : super(code: 'devpilot.process_execution');

  final int? exitCode;
  final String? stdout;
  final String? stderr;
  final bool timedOut;

  /// A short, secret-free excerpt of stderr suitable for the UI.
  String? get sanitizedStderr {
    final value = stderr?.trim();
    if (value == null || value.isEmpty) return null;
    return value.length > 600 ? '${value.substring(0, 600)}…' : value;
  }
}

/// A network download failed, was interrupted or failed verification.
class DownloadException extends DevPilotException {
  const DownloadException(
    super.message, {
    this.url,
    super.details,
    super.cause,
  }) : super(code: 'devpilot.download');

  final String? url;
}

/// A checksum or signature did not match the expected value.
class IntegrityVerificationException extends DevPilotException {
  const IntegrityVerificationException(
    super.message, {
    this.expected,
    this.actual,
  }) : super(code: 'devpilot.integrity');

  final String? expected;
  final String? actual;
}

/// A manifest was malformed or violated the manifest safety contract.
class ManifestException extends DevPilotException {
  const ManifestException(super.message, {super.details, super.cause})
      : super(code: 'devpilot.manifest');
}

/// A database migration, query or transaction failed.
class DatabaseException extends DevPilotException {
  const DatabaseException(super.message, {super.details, super.cause})
      : super(code: 'devpilot.database');
}

/// The operation was cancelled by the user.
class OperationCancelledException extends DevPilotException {
  const OperationCancelledException([super.message = 'The operation was cancelled by the user.'])
      : super(code: 'devpilot.cancelled');
}
