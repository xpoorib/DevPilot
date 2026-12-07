/// Central execution policy.
///
/// DevPilot never builds third-party commands from JSON. Manifests can only
/// reference executables from a fixed allowlist and pass *arguments*. The policy
/// additionally rejects shell metacharacters so that arguments cannot be turned
/// into a command chain on any downstream layer.
library;

import 'package:devpilot/core/exceptions/devpilot_exception.dart';

/// The policy applied before any process is started.
class CommandPolicy {
  const CommandPolicy({
    this.allowedExecutables = defaultAllowedExecutables,
    this.maxArguments = 24,
    this.maxArgumentLength = 2048,
  });

  /// Executables DevPilot may invoke. Version probes are read-only.
  static const Set<String> defaultAllowedExecutables = <String>{
    // Version probes / inspection.
    'python', 'python3', 'py', 'java', 'javac', 'node', 'npm', 'npx', 'pnpm',
    'yarn', 'dart', 'flutter', 'php', 'composer', 'dotnet', 'nuget', 'mvn',
    'gradle', 'gradlew', 'go', 'cargo', 'rustc', 'rustup', 'ruby', 'gem',
    'kotlinc', 'swift', 'rscript', 'perl', 'lua', 'elixir', 'erl', 'scala',
    'ghc', 'cabal', 'zig', 'julia', 'gcc', 'g++', 'gdb', 'clang', 'clang++',
    'cc', 'make', 'cmake', 'ninja', 'msbuild', 'git', 'gh', 'code', 'code-insiders',
    'devenv', 'postman', 'docker', 'winget', 'choco', 'scoop', 'pip', 'pip3',
    'uv', 'poetry', 'tsc', 'where', 'where.exe', 'which', 'pwsh', 'powershell',
    'cmd',
    // Windows built-ins used strictly for read-only inspection or elevated
    // installs of allowlisted package managers.
    'icacls', 'reg', 'chcp', 'whoami', 'hostname', 'systeminfo', 'ver',
    'chmod', 'ls', 'test', 'uname', 'sh', 'bash',
    // Additional manifest-declared probe binaries (detection only).
    'adb', 'sdkmanager', 'deno', 'bun', 'bundle', 'bundler',
    'stack', 'gofmt', 'ctest', 'mix', 'ng', 'nest', 'nvm', 'fvm', 'wt',
    'rails', 'scalac', 'kotlin', 'luajit', 'mingw32-make', 'gmake', 'csc',
    'cl', 'studio', 'studio64', 'idea', 'idea64', 'webstorm', 'webstorm64',
    'phpstorm', 'phpstorm64', 'pycharm', 'pycharm64', 'r',
    // Archive utilities used by the support-bundle export path.
    'zip', 'tar', 'unzip', 'gzip', 'explorer', 'xdg-open', 'open',
  };

  /// Package-manager executables that may perform install/uninstall operations.
  static const Set<String> mutatingExecutables = <String>{
    'winget', 'choco', 'scoop', 'npm', 'pnpm', 'yarn', 'pip', 'pip3', 'uv',
    'poetry', 'composer', 'cargo', 'nuget', 'mvn', 'gradle', 'dotnet', 'rustup',
    'flutter', 'dart', 'gh', 'git', 'pwsh', 'powershell', 'sdkmanager',
  };

  /// Allowlisted executables.
  ///
  /// Every entry must be lowercase: lookups lowercase the candidate's base name
  /// because Windows is case-insensitive, so `Rscript` could never match
  /// `rscript` and the manifest using it would be rejected.
  final Set<String> allowedExecutables;
  final int maxArguments;
  final int maxArgumentLength;

  /// Characters that would allow command chaining if any layer ever used a
  /// shell. They are rejected outright to keep the guarantee independent of the
  /// execution backend.
  static final RegExp _forbiddenCharacters = RegExp(r'[;&|`$<>\x00\r\n]');

  /// Validates an executable name or path.
  String validateExecutable(String executable) {
    final value = executable.trim();
    if (value.isEmpty) {
      throw const ValidationException('The executable must not be empty.');
    }
    final baseName = value
        .replaceAll(r'\', '/')
        .split('/')
        .last
        .toLowerCase()
        .replaceAll(RegExp(r'\.(exe|bat|cmd|com|ps1)$'), '');
    if (!allowedExecutables.contains(baseName)) {
      throw ValidationException(
        'Refusing to execute "$baseName": it is not in the DevPilot allowlist.',
        details: 'executable=$value',
      );
    }
    return value;
  }

  /// Validates an argument vector.
  List<String> validateArguments(List<String> arguments) {
    if (arguments.length > maxArguments) {
      throw ValidationException(
        'Too many arguments (${arguments.length}); the limit is $maxArguments.',
      );
    }
    for (final argument in arguments) {
      if (argument.length > maxArgumentLength) {
        throw const ValidationException('An argument exceeds the maximum length.');
      }
      if (_forbiddenCharacters.hasMatch(argument)) {
        throw ValidationException(
          'An argument contains a forbidden character.',
          details: 'argument=${_redact(argument)}',
        );
      }
    }
    return arguments;
  }

  /// Returns `true` when [executable] may mutate system state.
  bool isMutating(String executable) {
    final baseName = executable
        .replaceAll(r'\', '/')
        .split('/')
        .last
        .toLowerCase()
        .replaceAll(RegExp(r'\.(exe|bat|cmd|com|ps1)$'), '');
    return mutatingExecutables.contains(baseName);
  }

  /// Validates a URL before it is used for a download.
  static void validateDownloadUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      throw ValidationException('The download URL is malformed.');
    }
    if (uri.scheme != 'https') {
      throw ValidationException(
        'Downloads must use HTTPS. Refusing "${uri.scheme}:".',
        details: 'host=${uri.host}',
      );
    }
    if (uri.host.isEmpty) {
      throw const ValidationException('The download URL has no host.');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const ValidationException('Download URLs must not contain credentials.');
    }
    // Ports other than 443 are not expected from official vendor endpoints.
    if (uri.hasPort && uri.port != 443) {
      throw const ValidationException('Download URLs must use the default HTTPS port.');
    }
  }

  /// Whitelisted hosts for archive-based installers. Anything else must go
  /// through a package manager provider.
  static const Set<String> trustedArchiveHosts = <String>{
    'nodejs.org',
    'go.dev',
    'dl.google.com',
    'storage.googleapis.com',
    'dotnetcli.azureedge.net',
    'dotnetcli.blob.core.windows.net',
    'cdn.azul.com',
    'api.adoptium.net',
    'github.com',
    'objects.githubusercontent.com',
    'static.rust-lang.org',
    'ziglang.org',
    'julialang-s3.julialang.org',
    'www.python.org',
    'downloads.python.org',
    'getcomposer.org',
    'get.scoop.sh',
  };

  /// Throws when [url] is not hosted by a trusted archive host.
  static void assertTrustedArchiveHost(String url) {
    validateDownloadUrl(url);
    final host = Uri.parse(url).host.toLowerCase();
    final trusted = trustedArchiveHosts.any(
      (allowed) => host == allowed || host.endsWith('.$allowed'),
    );
    if (!trusted) {
      throw ValidationException(
        'Downloads from "$host" are not permitted by the DevPilot policy.',
      );
    }
  }

  String _redact(String value) {
    // Arguments that look like secrets are not echoed back into logs.
    final lowered = value.toLowerCase();
    const markers = <String>['token', 'secret', 'password', 'apikey', 'api_key', 'auth'];
    for (final marker in markers) {
      if (lowered.contains(marker)) return '<redacted>';
    }
    return value;
  }
}
