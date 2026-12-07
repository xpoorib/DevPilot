# Adapters

An adapter is the only object in DevPilot that knows how a specific package
manager spells "install", "list" and "uninstall". Everything above it works with
`PackageManagerAdapter` and never with a concrete manager.

## The contract

`lib/adapters/package_managers/package_manager_adapter.dart`

```dart
abstract class PackageManagerAdapter {
  PackageManagerAdapter({
    required ProcessRunner processRunner,
    CommandPolicy policy = const CommandPolicy(),
  });

  // ---- identity -------------------------------------------------------
  String get id;                        // stable id used by manifests
  String get displayName;
  String get executableName;            // probed on PATH
  List<String> get versionArguments;    // e.g. ['--version']
  List<String> get executableCandidates; // e.g. ['winget', 'winget.exe']
  bool get platformSupported;
  bool get typicallyRequiresElevation;
  Set<String> get supportedOperations;  // install/uninstall/upgrade/list/search

  // ---- capabilities ---------------------------------------------------
  Future<PackageManagerAvailability> probe();   // implemented by the base

  Future<ProviderOperationResult> install(String packageId, {
    required OperationLog log,
    void Function(String message)? onProgress,
    CancellationToken? cancellation,
  });
  Future<ProviderOperationResult> uninstall(...);
  Future<ProviderOperationResult> upgrade(String? packageId, {...});
  Future<List<PackageRecord>> listInstalled({Duration? timeout});
  Future<List<PackageRecord>> search(String query, {Duration? timeout});

  // ---- what subclasses actually implement ------------------------------
  List<String> installArguments(String packageId);
  List<String> uninstallArguments(String packageId);
  List<String> upgradeArguments(String? packageId);
  // `parseList` / `search` output parsing is written per manager; there is no
  // universal output format to abstract over.
}
```

`ProviderOperationResult` carries `providerId`, `success`, `message`, `exitCode`,
`logPath`, `stdout`, `stderr`, `cancelled`, `timedOut` and
`requiresVerification`. `requiresVerification` defaults to `true`: a zero exit
code is never treated as proof that the tool is installed, so every install is
followed by a detection pass.

## Non-negotiable rules

1. **No shell.** Processes are started with `Process.start(executable,
   arguments, runInShell: false)`. Commands are never concatenated into strings.
2. **Policy is enforced here too.** `_execute` validates the executable and the
   full argument vector with `CommandPolicy` before spawning. `ProcessRunner`
   validates as well; the duplication is intentional so neither layer can be
   bypassed by refactoring the other.
3. **No silent elevation.** Adapters expose `typicallyRequiresElevation` and the
   UI warns. DevPilot never relaunches itself elevated behind your back.
4. **No assumed presence.** `probe()` is called before an operation. A missing
   manager produces an availability record with a reason, not an exception.
5. **Streamed output.** Every line goes to the `OperationLog` so a failure can be
   explained later with the real tool output.
6. **Timeouts.** The base class enforces a 20-minute ceiling and terminates the
   process tree on timeout or cancellation.

## Adding a manager

```dart
final class DenoAdapter extends PackageManagerAdapter {
  DenoAdapter({required super.processRunner});

  @override
  String get id => 'deno';
  @override
  String get displayName => 'Deno';
  @override
  String get executableName => 'deno';
  @override
  List<String> get versionArguments => const <String>['--version'];
  @override
  bool get platformSupported => true;
  @override
  bool get typicallyRequiresElevation => false;

  @override
  Set<String> get supportedOperations =>
      const <String>{'install', 'uninstall', 'list', 'search'};

  @override
  List<String> installArguments(String packageId) =>
      <String>['install', '--global', '--allow-all', packageId];

  @override
  List<String> uninstallArguments(String packageId) =>
      <String>['uninstall', '--global', packageId];

  @override
  List<String> upgradeArguments(String? packageId) =>
      <String>[
        'install',
        '--global',
        '--allow-all',
        '--force',
        if (packageId != null) packageId,
      ];

  @override
  List<String> listArguments() => const <String>['info', '--global'];
}
```

Then:

1. Allowlist the executable in `CommandPolicy.defaultAllowedExecutables` and add
   it to `mutatingExecutables`.
2. Register it in `PackageManagerRegistry`.
3. Add the id to the Settings "preferred package manager" list.
4. Add the id to `PackageManagerRegistry` and to `ManifestSchema.providerKinds`
   only if a provider needs a genuinely new *kind*. Providers reference managers
   through `packageManager`, so most adapters need no schema change at all.
5. Write tests for the generated argument vectors and at least one policy
   rejection (see `test/adapter/winget_adapter_test.dart`).

## Registry behaviour

`PackageManagerRegistry` probes lazily and caches each result for ten minutes.
`invalidate(id)` is called after an install or uninstall so the next probe
reflects reality. `probeAll()` runs the probes and is what the Package Managers
screen renders.

Nothing in the registry starts automatically. A manager is probed when a screen
or an installation needs it.

## Archive installer

`ArchiveInstallProvider` handles tools distributed as a plain download rather
than through a manager:

1. Validate the URL: HTTPS, and the host must be in
   `CommandPolicy.trustedArchiveHosts`.
2. Always compute SHA-256. Verify against the provider's published checksum file
   when `checksumUrlTemplate` exists; otherwise the user must explicitly opt in
   to an unverified install.
3. Extract into `<root>/.staging`, then move to `<root>/<tool>/<version>` so a
   failed extraction never leaves a half-populated version folder.
4. Verify the executable starts and reports the expected version.
5. On any failure, delete the staging folder and the downloaded archive.

The provider refuses existing target folders. Overwriting requires
`confirmedOverwrite`, which only the explicit user confirmation path sets.
