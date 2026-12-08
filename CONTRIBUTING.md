# Contributing to DevPilot

Thanks for taking the time. This document covers the workflow, the standards CI
enforces, and the review checklist so a pull request does not bounce for style
reasons.

## Before you start

* Search existing issues and discussions first.
* For anything larger than a bug fix, open an issue describing the user problem
  before writing code. A rejected PR costs everyone more than a short discussion.
* Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). The layer boundaries are not
  stylistic — the tests depend on them.

## Set up

```powershell
git clone https://github.com/xpoorib/DevPilot.git
cd DevPilot
flutter pub get
flutter run -d windows
```

Flutter 3.35 or newer (CI pins 3.50.2), Visual Studio 2022 or 2026 with the C++ desktop workload. Full detail in
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Branching

| Branch | Purpose |
| --- | --- |
| `main` | Always releasable. Protected; changes arrive through pull requests. |
| `feat/<topic>` | New capability |
| `fix/<topic>` | Bug fix |
| `docs/<topic>` | Documentation only |
| `chore/<topic>` | Build, CI, tooling |

Rebase on `main` rather than merging it back into your branch; a linear history is
easier to bisect.

## Commit messages

Conventional Commits, one logical change per commit:

```
feat(version-manager): support delegated switch for rustup

Adds a strategy override so switching a Rust toolchain runs the vendor
command instead of editing PATH. The UI now previews the command.
```

Types in use: `feat`, `fix`, `docs`, `test`, `refactor`, `perf`, `build`, `ci`,
`chore`.

## What CI checks

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
python3 scripts/validate_manifests.py
flutter test
flutter build windows --release
```

Run the first four locally before pushing. The fifth runs after the tests pass.

## Code standards

* Match the surrounding code. Casts, types and null-safety are strict; avoid
  `dynamic` in `core/`.
* No `print`. Log through `LogService`.
* Never spawn a process outside `ProcessRunner` or a package-manager adapter.
* Never construct a shell command string. Build argument lists.
* Do not add a dependency for something the standard library does well. If a
  package is genuinely needed, justify it in the PR description — DevPilot
  deliberately keeps its dependency set small so the supply chain stays auditable.

## Tests

Every behavioural change needs a test, and every bug fix needs a test that fails
before the fix.

* Pure logic goes in `test/unit`.
* Database behaviour goes in `test/database` using `DevPilotDatabase.inMemory()`.
* Catalogue changes go in `test/manifest` (it validates the real shipped files).
* Adapters, the queue, PATH handling and the coordinator go in `test/adapter`.
* Components go in `test/widget`, rendered in both themes.

Tests must not use the network, a real package manager, or administrator rights.

## Manifest changes

If you add or edit a tool:

1. Follow the field list in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#adding-a-tool).
2. Run `python3 scripts/validate_manifests.py` and `flutter test test/manifest`.
3. Do not declare `install` without a real provider.
4. If a tool has no official installer, say so in `notes` and leave the
   provider list empty. Honest gaps are a feature of this project.

## Documentation

Update the docs in the same PR that changes behaviour. If you add a screen, add it
to the README feature list. If you add a tool, `docs/SUPPORTED_TOOLS.md` should be
regenerated rather than hand-edited.

## Review checklist

A reviewer will ask:

- [ ] Does the change respect the layer boundaries?
- [ ] Is failure reported honestly, with a specific message and exit code where relevant?
- [ ] Can the user undo it (backup, confirm, cancel) if it mutates the machine?
- [ ] Does it avoid claiming a capability that is not implemented?
- [ ] Are paths validated and processes allowlisted?
- [ ] Are tests present and meaningful (not just coverage theatre)?
- [ ] Do the docs and screenshots still tell the truth?

## Licence

Contributions are accepted under the MIT licence in [LICENSE](LICENSE). By opening
a pull request you confirm you have the right to submit the code under those
terms.
