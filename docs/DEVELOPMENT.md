# Development

## Prerequisites

| Tool | Version | Notes |
| --- | --- | --- |
| Flutter | 3.35+ | CI pins 3.50.2. 3.35 is the true minimum: it is the first release with `AppBarThemeData` and `InputDecorationThemeData`. Dart 3.8 ships with it. |
| Visual Studio 2022 | 17.6+ | "Desktop development with C++" workload is required for the Windows runner. |
| Windows SDK | 10.0.19041+ | |
| Python | 3.9+ | Only for `scripts/validate_manifests.py` and icon generation. Not a runtime dependency. |
| Inno Setup 6 | 6.2+ | Only for building the installer. |

```powershell
flutter doctor -v
flutter config --enable-windows-desktop
```

## First build

```powershell
flutter pub get
flutter run -d windows
```

`flutter run` gives hot reload. Release:

```powershell
flutter build windows --release
```

The Windows build needs no network access. `sqlite3_flutter_libs` compiles
`sqlite3.dll` from the amalgamation committed under `third_party/sqlite3/`
(see its README for provenance and checksums); `windows/CMakeLists.txt` points
`FETCHCONTENT_SOURCE_DIR_SQLITE3` at that copy so CMake never downloads it. If
you need to build against a different SQLite, pass your own override:

```powershell
flutter build windows --release -- \
  -DFETCHCONTENT_SOURCE_DIR_SQLITE3=C:/path/to/sqlite-amalgamation
```

`flutter build windows` does not forward extra arguments, so for an ad-hoc
configure use `cmake -S windows -B build/windows/x64 -G "Visual Studio 17 2022"
-A x64 -DFETCHCONTENT_SOURCE_DIR_SQLITE3=...` directly.

### Why the build was failing on some networks

Before the amalgamation was vendored, the plugin ran this during configure:

```cmake
FetchContent_Declare(sqlite3 URL https://sqlite.org/2026/sqlite-autoconf-3520000.tar.gz)
```

Any machine that could not complete a TLS handshake with `sqlite.org` — a
corporate proxy, a TLS-inspecting middlebox, a restrictive egress policy — failed
with `CUSTOMBUILD : error : downloading ... status_code: 35` and then `MSB8066`,
which reads like a compiler error but is a download error. Vendoring removes the
dependency. The version the *plugin* asks for is irrelevant once the override is
set, which is why `pubspec.lock` is committed: without it the plugin version, and
therefore that URL, changed on every fresh `flutter pub get`.

## Project layout

See [ARCHITECTURE.md](ARCHITECTURE.md). The rules that matter while editing:

* `lib/features/**` may use Flutter and Riverpod. It must not construct services,
  call `Process.run`, or touch `File`.
* `lib/core/services/**` may use `dart:io` and repositories. It must not import
  Flutter widgets.
* `lib/core/models/**` and `lib/core/utilities/**` are pure Dart. They must not
  import `dart:io`, `dart:ui`, or services.
* `lib/adapters/**` is the only place that knows concrete package-manager
  command lines.

These boundaries are enforced by review, and the utility/model split also keeps
the pure-logic tests fast.

## Code style

* `dart format` with the repository settings; CI fails on unformatted code.
* `analysis_options.yaml` enables strict casts, inference, raw types and
  `flutter_lints`. `flutter analyze --fatal-infos` is the gate.
* Prefer explicit types at API boundaries and in callbacks
  (`(BuildContext context, int index)`), not `_`-only parameter lists.
* No `print`. Use `LogService` (or `console_log` in adapters) so output is
  captured by log files.
* No `dynamic` in the core layer. Parse JSON into typed models, and keep unknown
  fields in an `extra` map if they must round-trip.

## Adding a tool

1. Add a manifest object to the right file under `assets/manifests/tools/`.
2. Required fields: `id` (lower_snake_case), `name`, `category`,
   `description`, `website`, `documentation`, `platforms`, `executables`,
   `detection`, `capabilities`, `tags`.
3. `detection.executable` must be allowlisted in
   `lib/core/security/command_policy.dart`.
4. Providers must use an implemented `kind` (`winget`, `chocolatey`, `scoop`,
   `http_archive`). Archive providers require an HTTPS URL template and, ideally a
   checksum URL template.
5. Run `python3 scripts/validate_manifests.py` — it must exit 0.
6. `flutter test test/manifest` validates the same catalogue through the Dart
   schema, so both must agree.

Do not declare `install` in `capabilities` unless a real provider exists.

## Adding a package manager

See [ADAPTERS.md](ADAPTERS.md).

## Adding a screen

1. Add a value to `AppSection` in `lib/app/navigation.dart` with its id, label
   and icons.
2. Place it in `primary`, `secondary` or `footer`.
3. Create `lib/features/<name>/<name>_screen.dart`.
4. Add the case to `_SectionHost` in `lib/app/shell/app_shell.dart`.
5. If it needs new state, add a provider to `lib/app/providers.dart` — do not
   read services from the container inside `build`.

## Testing

```bash
flutter test                          # everything
flutter test test/unit                # pure logic only
flutter test test/database            # migrations + repositories
flutter test test/manifest            # the shipped catalogue
flutter test test/adapter             # adapters, queue, PATH, coordinator
flutter test test/widget              # component rendering
flutter test --coverage
```

Guidelines:

* Tests must not require network access, a real package manager, or administrator
  rights.
* Use `DevPilotDatabase.inMemory()` rather than a temp file unless the test is
  specifically about reopening a file.
* Use `Directory.systemTemp.createTempSync` for filesystem tests and always
  clean up with `addTearDown`.
* Prefer fakes that implement the real interface (`SystemEnvironmentService`,
  `InstallationCoordinator`, `ProcessRunner`) over mocks, so constructor changes
  surface as compile errors.

## Debugging

| Symptom | Where to look |
| --- | --- |
| Scan finds nothing | `logs/` — probe errors are recorded per executable |
| Install job stuck | Download Centre → job row → log path |
| PATH change missing | Environment → Backups → restore the previous value |
| Manifest rejected | Diagnostics lists `catalogueErrors` with the source file |

The log service records at `debug` level by default and writes both to the
activity table (secret-free summaries) and to `logs/` (full detail). For a noisy
investigation, tail `logs/` while reproducing the problem; operation logs contain
the complete process output for that run.

## CI

`.github/workflows/ci.yml`:

1. Format check, `flutter analyze --fatal-infos`, manifest validation, tests.
2. Windows release build on success.

Both jobs pin Flutter 3.50.2, which is the version the theme code was verified
against. `pubspec.yaml` allows 3.35 and newer so a slightly older SDK still
resolves. A change that only passes on a newer SDK should be
avoided; if a newer API is required, bump the pin and both jobs together.

Notes for anyone debugging CI:

* Analysis fails on errors and warnings; lint infos are reported separately by an
  advisory step so a formatting-only backlog cannot block a correctness fix.
  Bring the tree to zero infos when you touch it.
* Each of pub-get, analyze and test echoes its failure through a GitHub
  annotation. Workflow logs are downloadable only from GitHub's result storage;
  annotations come back through the checks API, which is enough to diagnose a
  failure from a machine that cannot reach that storage.
* The workflow deliberately has no `concurrency` group. A queued or cancelled
  run sharing a group with the next push made CI appear to fail at startup with
  zero jobs.
* Actions minutes are consumed per run. Rapid successive pushes to the same
  branch each start a run; batch a fix locally where you can.
