<div align="center">

<img src="assets/icons/logo_mark.png" alt="DevPilot" width="96" height="96" />

# DevPilot

**One desktop console for the tools a Windows developer actually installs.**

Discover · Install · Verify · Switch versions · Manage PATH · Profile projects

[![CI](https://github.com/xpoorib/DevPilot/actions/workflows/ci.yml/badge.svg)](https://github.com/xpoorib/DevPilot/actions/workflows/ci.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.35%2B-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%2F11%20x64-0078D4?logo=windows&logoColor=white)](#platform-support)
[![License](https://img.shields.io/badge/license-MIT-8B7BFF)](LICENSE)

</div>

---

## What DevPilot is

DevPilot detects what is already installed on your machine, shows the real
versions it found, and lets you install, verify, update, remove and switch
between versions from a single window. It reads its entire tool catalogue from
validated JSON manifests, drives each ecosystem through that ecosystem's own
official installer, and keeps everything — including a full operation log — on
your disk.

It is **not** a wrapper around a cloud service. There is no account, no
telemetry, and no network traffic beyond the explicit downloads you start.

### Design commitments

| Commitment | How it is enforced |
| --- | --- |
| No hidden installs | Every install is queued, visible in the Download Centre, and cancellable. |
| No blind overwrites | Existing target folders are refused unless you explicitly confirm. |
| No unverified success | Downloads are checksum-verified; installs are verified by re-probing the tool. |
| No silent environment edits | PATH changes create an encrypted backup first and are restorable from the UI. |
| No arbitrary execution | Manifests may reference only allowlisted executables and pass arguments, never shell strings. |
| No fabricated data | The dashboard renders only values read from SQLite or the local machine. |

---

## Features

### Dashboard
Live inventory built from the detection database: tools detected per category,
toolchain version spread, available updates, diagnostics health, active
downloads, recent operations and a real system summary (host, user, platform,
PATH duplicate/missing counts). No placeholder statistics.

### Languages — 22 entries
Python, Java, JavaScript, TypeScript, Dart, PHP, C, C++, C#, Go, Rust, Ruby,
Kotlin, Swift, R, Perl, Lua, Elixir, Scala, Haskell, Zig, Julia.

Each entry has a real detection rule (executable probe, PATH lookup or registry
key), a version pattern, and providers where an official installer exists.

### Frameworks — 25 entries
Frontend, backend, mobile and cross-platform frameworks (React, Vue, Svelte,
Astro, Next.js, Nuxt, Angular, Express, NestJS, Django, Flask, FastAPI,
Laravel, Symfony, Rails, Phoenix, Spring Boot, ASP.NET Core, .NET MAUI,
Flutter, React Native, Electron, Tauri, Kotlin Multiplatform, Solid).
DevPilot documents *how* each framework is installed in its ecosystem and
detects the runtime prerequisites. It does not pretend a universal framework
installer exists.

### SDKs & Runtimes — 11 entries
Node.js, .NET SDK, Java JDK, Android SDK, Flutter SDK, Dart SDK, PHP runtime,
Python runtime, Go SDK, Rust toolchain, Windows SDK — including version
catalogues where a vendor publishes them.

### Package managers — 15 integrations
winget, Chocolatey, Scoop, npm, pnpm, Yarn, pip, uv, Poetry, Composer, Cargo,
NuGet, Maven, Gradle, Bundler. Every manager is probed before use; a manager is
never assumed to be installed.

### Developer tools — 17 entries
Git, GitHub CLI, VS Code, Visual Studio, Android Studio, IntelliJ IDEA,
WebStorm, PhpStorm, PyCharm, Postman, Docker Desktop, CMake, Ninja, Make,
Windows Terminal, nvm-windows and FVM.

### Version manager
Lists every detected version of a tool with its folder, marks the active one,
and switches versions using one of three explicitly labelled strategies:

* **DevPilot managed** — versions live in isolated directories; switching
  reorders the user PATH (with a backup).
* **Delegated** — the vendor manager remains the source of truth (rustup, nvm,
  FVM, `global.json`); DevPilot runs the documented command and shows it first.
* **Read-only** — the tool is inspected and verified but not switched, and the
  UI says so instead of offering a broken button.

### Environment variables
User and system scope shown separately, system edits blocked without elevation,
secret-looking values masked by default, every change confirmed with a
before/after diff, and an encrypted backup written before the write. PATH gets a
dedicated editor with duplicate and missing-entry detection.

### Project profiles
Create, edit, duplicate, delete and activate profiles; associate a project
folder; import/export JSON; detect missing dependencies before activation; six
built-in templates. Activation writes `.devpilot/versions.json` and records
per-project pins. Profiles describe configuration — the UI never claims process
isolation that it does not provide.

### Diagnostics centre
Real checks over PATH health, broken managed installations, version conflicts,
missing dependencies, toolchain prerequisites and package-manager availability.
Repairs are individually confirmed, non-destructive by default, and backed up.

### Download & install centre
Concurrent queue with live progress, speed, ETA, cancel, retry and removal.
Interrupted jobs are marked failed on restart rather than resumed blindly.

### Activity logs
Every operation is recorded in SQLite (secret-free summary) and in a per-
operation log file (full process output). Searchable by level, category and
text.

### Settings
Theme (dark/light/system), density, reduced motion, startup scanning, destructive
confirmation, checksum policy, parallel downloads, preferred package manager,
retention, support-bundle export.

---

## Screenshots

Screenshots are captured from the release Windows build as the last step of the
checklist in [docs/INSTALLATION.md](docs/INSTALLATION.md). They are intentionally
not committed as placeholder art — an empty frame would misrepresent the app.

Until the first release build is published, the interface is described here:

| Screen | What it shows |
| --- | --- |
| **Dashboard** | Detected-tool counts, updates available, PATH health score, recent activity, quick actions |
| **Languages / SDKs / Developer tools** | Master list with search and filters (all, detected, not detected, updates) and a detail panel with providers, commands and detection evidence |
| **Frameworks** | Ecosystem grouping, prerequisite checks against your machine, official setup instructions |
| **Package managers** | Live availability per manager, version, executable path, and install/modify buttons |
| **Version manager** | Every installed version per tool, the switching strategy in use, and the exact command or PATH change before it runs |
| **Environment variables** | User and system scope, PATH analysis with duplicates/missing entries, per-change backups and restore |
| **Profiles** | Profile list with validation status, editor dialog, folder association, import/export |
| **Diagnostics** | Findings by severity, health score, individually confirmed repairs, support-bundle export |
| **Downloads** | Queue with live progress, throughput, cancel, retry, and the log path for each job |
| **Activity logs** | Filterable history of every operation with status, duration and summary |

---

## Platform support

| Platform | Status |
| --- | --- |
| Windows 10 / 11 x64 | **Primary target.** Full detection, installation, PATH and registry features. |
| Windows on ARM64 | Builds and runs; per-tool ARM availability depends on the provider. |
| Linux / macOS | **Development only.** The app builds and runs with a read-only environment backend: detection and inspection work where tools exist, while registry, environment mutation and elevation-dependent actions report "unsupported on this platform" instead of pretending. |

The Windows-specific layers are `WindowsEnvironmentService` (registry via
PowerShell) and `RegistryProbe`. On other platforms DevPilot injects
`EnvironmentOverlayService`, which refuses mutation by design.

---

## Getting started

```powershell
git clone https://github.com/xpoorib/DevPilot.git
cd DevPilot
flutter pub get
flutter run -d windows
```

Requirements: Flutter 3.35 or newer (CI pins 3.50.2; Dart 3.8 is the minimum), Visual Studio 2022 or 2026 with the
"Desktop development with C++" workload, Windows 10 1809 or newer.

To produce a distributable installer (needs Inno Setup 6):

```powershell
.\scripts\build_installer.ps1
```

That writes `build\installer\DevPilot-<version>-windows-x64-setup.exe`. Pushing a
`v*` tag builds the same installer on CI and attaches it to a GitHub release.

Full setup, packaging and troubleshooting: **[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)**
and **[docs/INSTALLATION.md](docs/INSTALLATION.md)**.

---

## Architecture at a glance

```
lib/
├── main.dart                 Bootstrap, database init, error surface
├── app/                      Shell, navigation, providers, DI container
│   ├── dependency_container.dart   Composition root
│   ├── providers.dart              Riverpod state
│   └── shell/                      Sidebar, top bar, page frame
├── core/
│   ├── database/             SQLite connection, migrations, repositories
│   ├── services/             Detection, installation, PATH, diagnostics, profiles
│   ├── models/               Immutable domain models
│   ├── security/             Command policy, manifest schema, secret vault
│   ├── logging/              Structured logging
│   ├── utilities/            Version comparison, path validation, formatting
│   └── exceptions/           Typed error hierarchy
├── adapters/
│   ├── package_managers/     One adapter per manager + registry
│   └── tools/                HTTP archive installer
├── features/                 One folder per navigation section
└── shared/
    ├── themes/               Design tokens and ThemeData
    └── components/           Reusable UI primitives
```

Deeper diagrams, data flow and the manifest format: **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**.

### Data & safety model

* SQLite (via `sqlite3` FFI, `sqlite3_flutter_libs` for the native library) with
  forward-only migrations and explicit transactions.
* Manifests are validated against a schema before use; the executable allowlist
  in `CommandPolicy` is the single execution gate. Arguments are validated for
  shell metacharacters even though nothing is ever run through a shell.
* Environment backups are encrypted with a locally generated 256-bit key stored
  under `security/vault.key` with restrictive permissions.

---

## Testing

```bash
flutter analyze
flutter test
python3 scripts/validate_manifests.py
```

The suite covers version comparison, PATH analysis, command policy, the secret
vault, manifest schema and the complete bundled catalogue, database migrations
and repositories, the winget adapter's argument construction and policy
enforcement, the download queue lifecycle (completion, failure, retry,
cancellation, persistence), the PATH manager's backup/restore cycle, the
installation coordinator's validation and overwrite guards, and the shared
widget components under both themes.

`flutter analyze` reports no errors or warnings. The test suite compiles and
runs on the pinned SDK; the four failures the first real run surfaced were bugs
in the tests and one real bug in PATH restore, all fixed. See
[CHANGELOG.md](CHANGELOG.md) for the state of the build.

---

## Roadmap

See [docs/ROADMAP.md](docs/ROADMAP.md). Highlights: MSIX packaging with
signatures, scheduled update checks, Windows ARM64 provider coverage, and a
scriptable CLI that shares the same service layer.

---

## Contributing, security, licence

| Document | Contents |
| --- | --- |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Branch model, commit standards, review checklist |
| [SECURITY.md](SECURITY.md) | Threat model, disclosure process, hardening details |
| [CHANGELOG.md](CHANGELOG.md) | What exists today and what is deliberately missing |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Layers, pipelines, data model, security boundaries |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | Toolchain setup, layout rules, testing, extending |
| [docs/INSTALLATION.md](docs/INSTALLATION.md) | Portable build, installer, first run, release checklist |
| [docs/SUPPORTED_TOOLS.md](docs/SUPPORTED_TOOLS.md) | The full generated catalogue matrix |
| [docs/ADAPTERS.md](docs/ADAPTERS.md) | The adapter contract and how to add a package manager |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Next, wanted, and explicitly out of scope |

MIT © DevPilot contributors — [LICENSE](LICENSE).
