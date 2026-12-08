# Changelog

All notable changes are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[semantic versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **A real installer.** `installer/devpilot.iss` (Inno Setup 6) replaces the
  placeholder that `docs/INSTALLATION.md` described but never shipped. Per-user by
  default with a machine-wide override, x64 only, Windows 10 1809+, and it never
  edits PATH — DevPilot manages PATH itself. Uninstalling leaves
  `%LOCALAPPDATA%\DevPilot` alone unless the user opts to delete it, and the
  prompt defaults to keeping it.
- `scripts/build_installer.ps1` builds the app, reads the version from
  `pubspec.yaml`, locates `ISCC.exe` through the registry, conventional paths and
  PATH, compiles the installer, and prints its SHA-256.
- `.github/workflows/release.yml` builds and publishes the installer on a `v*` tag,
  or as a workflow artifact on demand. It refuses to package when the tag
  disagrees with `pubspec.yaml`, or when analysis, tests or the release build fail.
- Vendored the SQLite 3.54.1 amalgamation under `third_party/sqlite3/` and pointed
  `windows/CMakeLists.txt` at it through `FETCHCONTENT_SOURCE_DIR_SQLITE3`. See
  "Fixed" below for why. Candidates for future work are tracked in
  [docs/ROADMAP.md](docs/ROADMAP.md).

### Changed

- **Toolchain moved from Flutter 3.24.5 to 3.50.2 (Dart 3.14.2).** This is a
  required move, not a preference: Flutter 3.39 is the first release that
  detects Visual Studio 2026 (major 18), and `windows-latest` now ships only
  that, so a 3.24.5 build cannot succeed on a current machine. The theme classes
  were renamed alongside it — `CardTheme`, `DialogTheme`, `TabBarTheme`,
  `AppBarTheme` and `InputDecorationTheme` are `InheritedTheme` widgets now, and
  the data classes took the `*ThemeData` names. `lib/shared/themes/app_theme.dart`
  builds the `*ThemeData` types. There is no source form that compiles against
  both sides of those renames (`CardThemeData` does not exist at all in 3.24.5),
  which is why the floor in `pubspec.yaml` moved.
- The floor is **Flutter 3.35 / Dart 3.8**, not the pinned CI version. The rename
  landed in two steps: `CardThemeData`, `DialogThemeData` and `TabBarThemeData` in
  3.27, then `AppBarThemeData` and `InputDecorationThemeData` in 3.35. 3.35 is the
  first release where the file compiles at all. CI pins 3.50.2, which is what the
  theme code was verified against, but an older SDK between 3.35 and 3.49 resolves
  and builds.
- `flutter_lints` 4.0 → 5.0.

### Fixed

- **`flutter build windows` no longer downloads SQLite from `sqlite.org`.**
  `sqlite3_flutter_libs` fetches its amalgamation with `FetchContent` at CMake
  configure time, so a build on a network that resets the TLS handshake failed
  with `SSL connect error` and `MSB8066` — an error naming a download step and
  nothing about the application. The source is now committed, so the build has
  no network dependency at all. Provenance and checksums are recorded in
  [`third_party/sqlite3/README.md`](third_party/sqlite3/README.md).
- **Migrations are now atomic.** `migrations.dart` documented that each migration
  runs inside a transaction, but nothing opened one: every statement, the
  `schema_migrations` row and the `user_version` bump were separate implicit
  transactions. A failure part-way through left a schema ahead of its recorded
  version, and the next launch then failed on statements the half-applied
  migration had already executed. Each migration is now wrapped in the existing
  `transaction()` helper, so it commits entirely or not at all.
- The `schema_migrations` insert binds its timestamp as a parameter instead of
  interpolating it into the SQL string.

## [0.1.0] — initial development line

The first complete vertical slice of the application. Everything listed here is
implemented in this repository; Windows packaging is produced by CI and by the
release checklist, not checked into `main`.

### Added — platform and data

- Flutter desktop application targeting Windows 10/11 x64, extensible to Linux
  and macOS through a read-only environment backend.
- SQLite persistence over `sqlite3` FFI with `sqlite3_flutter_libs`, schema
  version 3, forward-only migrations and transactional writes.
- Ten tables: installations, tools, installation history, activity logs, project
  profiles, project version pins, settings, environment backups, download jobs and
  version catalogue.
- Composition root that constructs every service once and exposes it through
  Riverpod providers.
- Encrypted environment-backup vault with a locally generated 256-bit key.

### Added — catalogue

- 65 validated tool manifests: 22 languages, 11 SDKs and runtimes, 15 package
  managers and 17 developer tools.
- 25 framework definitions with ecosystem, prerequisites and official
  installation instructions.
- `scripts/validate_manifests.py` for offline validation in CI.
- Command-policy allowlist covering every manifest-declared probe executable.

### Added — services

- Detection engine over executable probes, PATH lookups and registry keys, with
  per-tool version extraction and no writes.
- Installation coordinator with provider resolution, version validation,
  duplicate-operation guards and no-overwrite protection.
- Verified HTTP archive installer with HTTPS + host allowlist, mandatory SHA-256,
  staging extraction and executable verification.
- Package-manager adapters for winget, Chocolatey, Scoop, npm, pnpm, Yarn, pip,
  uv, Poetry, Composer, Cargo, NuGet, Maven and Gradle, with a ten-minute
  availability cache and policy enforcement on every spawn.
- PATH manager with deduplication, missing-entry pruning, backups and restore.
- Version service with managed, delegated and read-only switching strategies and
  per-project marker writing.
- Project profile service with validation, missing-dependency detection,
  duplicate/import/export and six templates.
- Diagnostics service covering PATH health, broken managed installs, version
  conflicts, missing dependencies, toolchain prerequisites and manager
  availability, with individually confirmed repairs.
- Download queue with configurable concurrency, progress, cancel, retry, removal
  and restart recovery.

### Added — interface

- Dark-first design system with a light theme, Inter and JetBrains Mono, and
  design tokens exposed as a `ThemeExtension`.
- Thirteen navigation sections: dashboard, languages, frameworks, SDKs and
  runtimes, package managers, developer tools, version manager, environment
  variables, project profiles, diagnostics, downloads, activity logs, settings.
- Reusable components: status badges, surface cards, section headers, stat tiles,
  distribution bars, empty states and a master/detail tool browser.
- Install dialog with provider selection, command preview and live log tail;
  verify dialog with real version probing.

### Added — quality

- Test suite spanning version comparison, PATH analysis, path and command policy,
  the secret vault, the manifest schema and full catalogue, database migrations
  and transactions, adapter arguments and policy rejection, download-queue
  lifecycle, PATH backup/restore and coordinator guards, and component rendering
  in both themes.
- GitHub Actions workflow: format check, static analysis, manifest validation,
  tests, then a Windows release build.
- Documentation set: architecture, installation and release checklist,
  development guide, supported tools matrix, adapter guide, roadmap, security
  policy, contributing guide.

### Verification status

The project was written without a local Dart/Flutter toolchain and then put
through real CI for the first time. That first pass found and fixed:

- `test ^1.25.8` was unsolvable against the pinned SDK's `test_api 0.7.2`.
- Syntactically invalid Dart that no static reading caught: a C-style rest
  parameter, `StreamController<?>`, a `sync*` generator returning `Stream`,
  `namedGroup` on `Match`, duplicate members in const sets, a `const`
  constructor referencing runtime colours, PowerShell `$null` interpolated as
  Dart, and two `implements` classes missing a concrete interface member.
- Missing declarations: `inMemoryDatabasePath`, a `CancellationTokenLike`
  visible from the adapter base, `PointerDeviceKind`, `FlutterError`.
- An unused-member and dead-code sweep of roughly forty analyzer warnings.
- Four test failures: two tests were wrong about the product (`git` is
  mutating by design; base64 padding is normalised on decode), one test harness
  ignored the theme it passed, and one genuine bug — restoring a backup taken
  before PATH existed threw instead of deleting the variable.

`flutter analyze` is clean. The suite compiles and executes; the final state of
the full test run is recorded in the repository's CI history rather than
asserted here.

### Known limitations

- Windows binaries are produced by CI and by the documented release procedure;
  no binary artefacts are committed.
- Installation, PATH mutation and registry inspection are implemented against
  Windows. On Linux and macOS the app runs with a read-only backend and reports
  unsupported actions instead of simulating them.
- TypeScript, JavaScript, C# and pip are detected but not installed, because they
  ship inside another runtime; the UI explains this rather than offering a
  misleading install button.
- Docker Desktop and the JetBrains IDEs are detected and verified; their own
  installers handle service and VM setup that DevPilot does not orchestrate.
