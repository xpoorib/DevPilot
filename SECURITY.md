# Security policy

## Reporting a vulnerability

Do not open a public issue for a security problem. Report it privately through
GitHub's [security advisory](https://github.com/xpoorib/DevPilot/security/advisories/new)
form, or email the maintainers listed in the repository profile.

Include the version, the Windows build, reproduction steps, and the impact you
believe it has. You will get an acknowledgement within a few working days and a
coordinated disclosure date once the issue is confirmed.

## Threat model

DevPilot runs with the privileges of the user who started it and, when the user
chooses, elevated. The properties it tries to guarantee:

| Property | Mechanism |
| --- | --- |
| Manifests cannot execute arbitrary commands | Schema validation plus a fixed executable allowlist; arguments are passed, never shell-interpreted |
| Downloads are authentic | HTTPS only, host allowlist for archives, SHA-256 verification, refusal on mismatch |
| The filesystem cannot be escaped | `PathValidator` rejects traversal and confines destructive operations to the DevPilot root |
| Secrets are not stored in plaintext | Environment backups are encrypted with a locally generated 256-bit key |
| Environment changes are reversible | Backup written before every change; restore is a first-class UI action |
| No silent privilege escalation | System-scope edits refuse without elevation and say so |
| No hidden network traffic | Only explicit downloads; no telemetry, no auto-update calls |

## Deliberately out of scope

DevPilot is **not** a security boundary against a compromised local account, a
malicious tool it installs, or an attacker who can already write to the DevPilot
data directory. Specifically:

* An installed tool can do whatever it wants once run. DevPilot verifies the
  publisher's checksum, not the publisher's intentions.
* The vault key lives on the same disk as the encrypted backups. It protects
  against casual inspection of the database and against accidental exposure in
  support bundles, not against an attacker with full local access.
* Manifests shipped in the repository are reviewed, but a modified local manifest
  set is trusted as much as the application binaries.
* PowerShell is used for registry and archive operations on Windows. Scripts are
  generated internally with quoted values; user input never becomes part of a
  script body.

## Hardening details worth knowing

* `Process.start(..., runInShell: false)` everywhere; shell metacharacters are
  rejected in arguments as defence in depth.
* Archive extraction targets a staging directory and is moved into place only
  after verification, so a truncated archive never becomes an install.
* Support bundles contain a `summary.txt` (platform, settings, installed tool
  paths), a copy of the manifest set and a copy of the SQLite database. They
  exclude the operation logs, the vault key and the log files. Because the
  database is included, the bundle contains *encrypted* environment backups and
  activity history — inspect a bundle before sharing it if your PATH contains
  internal hostnames or folder names you would rather not disclose. The
  ciphertext is useless without the vault key, which is never included.
* The activity log table stores secret-free summaries; detailed process output
  stays in files under `logs/operations` that never leave the machine.
* Package ids and versions are validated against `PathValidator.looksLikeVersion`
  before they can influence a path.

## Supported versions

Security fixes target the latest released minor version. Because releases are cut
from `main` with the checklist in [docs/INSTALLATION.md](docs/INSTALLATION.md),
older builds are expected to be upgraded rather than patched in place.
