# Architecture

DevPilot is a layered Flutter desktop application. The layers are strict: the UI
never spawns processes, adapters never touch the database, and the composition
root is the only place that knows about every concrete class.

```
┌─────────────────────────────────────────────────────────────┐
│ Presentation   features/*  shared/components  app/shell      │
│                Riverpod providers, no direct I/O             │
├─────────────────────────────────────────────────────────────┤
│ Application    core/services  (ToolService, DetectionEngine, │
│                InstallationCoordinator, VersionService,      │
│                PathManager, DiagnosticsService,              │
│                DownloadQueueService, ProfileService)         │
├─────────────────────────────────────────────────────────────┤
│ Domain         core/models, core/exceptions, core/utilities  │
├─────────────────────────────────────────────────────────────┤
│ Infrastructure core/database (SQLite), adapters/* (process),  │
│                core/security, core/logging                   │
└─────────────────────────────────────────────────────────────┘
```

## Composition root

`lib/app/dependency_container.dart` builds every object once, in dependency
order, and then hands the immutable container to `ProviderScope`. Widgets read
services through `lib/app/providers.dart`; nothing is constructed inside a
widget.

Bootstrap sequence:

1. Resolve the data root — `%LOCALAPPDATA%\DevPilot` on Windows, the application
   support directory elsewhere.
2. Create `logs/`, `logs/operations/` and `tools/`.
3. Open the SQLite database and run migrations.
4. Construct repositories, security services, process runner, environment
   backend and adapters.
5. Load and validate the bundled manifests.
6. Restore the download queue, marking interrupted jobs as failed.

`dispose()` closes the queue, flushes logs and closes the database.

## State management

Riverpod is used for one reason above all: explicit dependencies. The provider
graph is:

```
containerProvider (overridden at startup)
 ├── catalogueProvider            → ToolService snapshot + scan progress
 ├── downloadJobsProvider         → broadcast stream of DownloadJob
 ├── environmentProvider          → variables, PATH analysis, elevation
 ├── diagnosticsProvider          → AsyncValue<DiagnosticsReport>
 ├── packageManagerAvailabilityProvider → live probes
 ├── systemSummaryProvider        → host/user/PATH summary
 ├── historyProvider / activityProvider → SQLite reads
 └── profilesProvider / backupsProvider
```

Content screens are stateless with respect to services; they watch providers and
dispatch intents. Long-running work always returns a typed result that the UI
renders, so a failure is never swallowed into a snackbar-only path.

## Detection pipeline

```
ToolManifest.detection[]  (probe | path_lookup | registry)
        │
        ▼
DetectionEngine.detect(manifest)      ← ProcessRunner (allowlist),
        │                               RegistryProbe, FileSystemService
        ▼
List<DetectedInstallation>  (version, install path, executable path)
        │
        ▼
ToolService.scanAll()  ── transaction ──► installations table
        │                                  installation_history row
        ▼
CatalogueSnapshot (per-tool ToolOverview)
```

Detection is read-only. Version strings come from the tool itself (probe) or
from registry metadata; a probe that fails leaves the tool *not detected* rather
than "assumed installed".

## Installation pipeline

```
UI InstallDialog
   └─ DownloadQueueService.enqueueInstall()        returns job id
        └─ queue runs at most N jobs concurrently (setting)
             └─ InstallationCoordinator.install()
                  ├─ resolve manifest + provider, validate version string
                  ├─ refuse an existing target folder unless confirmed
                  ├─ archive provider:
                  │     download → SHA-256 (published or forced) →
                  │     extract to .staging → move to tools/<id>/<version> →
                  │     verify executable → record installation
                  ├─ package manager provider:
                  │     adapter.install() → probe → invalidate availability cache
                  │     → ToolService.rescanTool() for verification
                  └─ both:
                        history.start/finish, OperationLog file,
                        PATH update (user scope) with encrypted backup,
                        setActive()
```

Progress phases (`downloading`, `verifying`, `extracting/installing`,
`completed`) are mapped onto `DownloadStatus` so the queue UI is a pure function
of the job record.

## Version switching strategies

`VersionService.strategyFor(toolId, hasArchiveProvider:)` returns one of:

| Strategy | Meaning | Path effect |
| --- | --- | --- |
| `managedArchive` | DevPilot owns isolated version folders | Prepend the version folder to user PATH; backup first |
| `delegated` | Vendor manager owns switching (`rustup`, `nvm`, `fvm`, `global.json`) | Run documented command; PATH untouched |
| `readOnly` | No supported switching mechanism | Inspect/verify only; UI labels it |

The UI shows the strategy, explains it, and previews the exact command or PATH
mutation before it happens.

## Data model

SQLite schema v3 (`lib/core/database/migrations.dart`):

| Table | Purpose |
| --- | --- |
| `installations` | One row per detected/managed version, with source and active flag |
| `tools` | Catalogue metadata mirrored from manifests plus first/last seen |
| `installation_history` | Operation ledger (kind, status, summary, metadata JSON) |
| `activity_logs` | Secret-free log entries with level and category |
| `project_profiles` / `project_version_pins` | Profile definitions and per-folder pins |
| `settings` | Key/value application settings |
| `environment_backups` | Encrypted previous values of changed variables |
| `download_jobs` | Queue state, restorable across restarts |
| `version_catalogue` | Versions known to a provider, with source and release URL |

All multi-statement writes run inside `Database.transaction`, which rolls back on
any exception. Migrations are forward-only and guarded by `PRAGMA user_version`.

## Security boundaries

1. **Manifest schema** (`core/security/manifest_schema.dart`) rejects unknown
   provider kinds, non-HTTPS URLs, invalid ids and detection rules whose
   executable is not allowlisted.
2. **Command policy** (`core/security/command_policy.dart`) is applied twice: by
   `ProcessRunner` before spawn, and again inside `PackageManagerAdapter` so an
   adapter can never bypass it.
3. **Path validation** (`core/utilities/path_utils.dart`) confines destructive
   filesystem operations to the DevPilot root and rejects traversal segments and
   reserved device names.
4. **Secret vault** encrypts environment backups with a 256-bit key stored
   locally with restrictive permissions; plaintext secrets never enter the
   database, the log table or the UI by default.
5. **Elevation is explicit.** System-scope changes refuse without elevation and
   say so, rather than silently escalating.

## Error handling

A typed hierarchy under `core/exceptions` distinguishes validation,
not-found, path, process, permission and database failures. Services throw; the
UI catches at the interaction boundary and renders a specific message. Process
failures include exit code, timeout and cancellation state so the message can be
accurate.

## Testing strategy

* **Pure logic** — version parsing/ordering, PATH analysis, path policy, command
  policy, time formatting, profile JSON round-trips.
* **Infrastructure** — migrations, repository behaviour and transaction rollback
  against an in-memory database; secret vault round-trip, tamper and key
  isolation; the manifest schema over the entire shipped catalogue.
* **Adapters** — winget argument construction and policy rejection; the full
  download-queue lifecycle against a scripted coordinator.
* **Application services** — PATH manager backup → write → restore using an
  in-memory environment backend; installation coordinator validation and
  overwrite/uninstall guards with the real catalogue loaded from disk.
* **Widgets** — shared components rendered in both themes.

The suite deliberately avoids asserting on anything that requires a
network connection, a real package manager, or Windows-only registry access.

## Where to extend

| Goal | Touch |
| --- | --- |
| Support a new tool | Add a manifest entry (see [SUPPORTED_TOOLS.md](SUPPORTED_TOOLS.md)) |
| Support a new package manager | Implement `PackageManagerAdapter`, register it in `PackageManagerRegistry` |
| Add a repair | Add a `RepairKind` value, then attach a `RepairAction` to a `DiagnosticFinding` and handle it in `DiagnosticsService.applyRepair` |
| Add a screen | Add an `AppSection` value and a case in `_SectionHost` |
