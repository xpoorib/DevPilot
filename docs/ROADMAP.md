# Roadmap

Ordered by what would most reduce friction for a Windows developer. Items move
up when someone needs them; nothing here is a promise of a date.

## Shipped in 0.1

- 65-entry tool catalogue across languages, SDKs, runtimes, package managers and
  developer tools, plus 25 framework definitions.
- Real detection from PATH, vendor folders and the registry.
- Install, uninstall and verify through winget, Chocolatey, Scoop, the language
  managers and verified HTTP archives.
- Version manager with managed, delegated and read-only strategies.
- Environment variable and PATH management with encrypted backups and restore.
- Project profiles with folder association, pins, import/export and templates.
- Diagnostics with individually confirmed, reversible repairs.
- Download centre with progress, cancel, retry and restart recovery.
- Activity log in SQLite plus full per-operation process logs.

## Next

- **MSIX packaging** alongside the Inno Setup installer, so the app can be signed
  with a trusted certificate chain and installed per-user.
- **Scheduled update checks.** A background pass that *notifies* rather than
  upgrades, with an explicit "show me what changed" diff before anything runs.
- **Bulk operations.** Select several outdated tools and queue updates together,
  with per-tool rollback.
- **Provider catalogue browser.** Search inside winget/Chocolatey for a package
  and add it as a temporary catalogue entry without editing manifests by hand.
- **Windows Terminal profile integration.** Emit a fragment with the active
  toolchain pinned to a profile.

## Wanted

- **ARM64 provider coverage.** Several providers only publish x64; the UI should
  explain that rather than fail at download time.
- **Version catalogue refresh.** Persist vendor-published version lists so the
  "updates available" figure works offline for longer.
- **Custom manifest folders.** Let a team point DevPilot at an internal manifest
  set for their own tooling, validated with the same schema.
- **Diffable profile export.** A stable ordering and schema version so profiles
  can be code-reviewed in a repository.
- **CLI.** `devpilot install python@3.12` sharing the exact service layer, for
  scripted machine setup.

## Explicitly out of scope

- Process sandboxing or container-like isolation. Profiles describe configuration
  and are described that way.
- Cloud sync, accounts, or a hosted manifest service.
- Docker as a dependency.
- Silent telemetry.
- Bundling a private package feed.

## Ideas parked for later

- Plugin API for third-party adapters, with the same policy enforcement.
- Rollback of an entire install session as a unit.
- A "machine setup" export that reproduces a toolchain on another PC.
