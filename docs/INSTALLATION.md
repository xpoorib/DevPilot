# Installation

DevPilot ships as a Windows x64 desktop application. Two forms are supported:
a portable folder and an installer.

> **Status note.** Neither form is committed to the repository. The portable zip
> is produced by the `build-windows` CI job; the installer is produced by the
> `Release` workflow (or `scripts/build_installer.ps1` locally). No release has
> been published from this repository yet, so there is nothing to download — the
> sections below are how you produce either one yourself.

---

## Portable (recommended while evaluating)

1. Download `devpilot-windows-x64-portable.zip` from the latest release, **or**
   build it yourself:

   ```powershell
   flutter pub get
   flutter build windows --release
   Compress-Archive -Path build\windows\x64\runner\Release\* `
                    -DestinationPath DevPilot-0.1.0-windows-x64-portable.zip
   ```

2. Extract anywhere writable (for example `C:\Tools\DevPilot`).
3. Run `devpilot.exe`.

Data is written to `%LOCALAPPDATA%\DevPilot` regardless of where the executable
lives:

| Path | Contents |
| --- | --- |
| `devpilot.db` | SQLite database |
| `logs\` | Application log |
| `logs\operations\` | Per-operation process logs |
| `tools\` | DevPilot-managed installations |
| `security\vault.key` | Local encryption key for environment backups |
| `exports\` | Profile exports and support bundles |

Deleting the folder removes all DevPilot state. It does **not** uninstall tools
you installed from the Microsoft Store, winget, Chocolatey or Scoop — use their
own uninstallers.

---

## Installer (Inno Setup)

`installer/devpilot.iss` is the installer definition. It is real, checked in and
used by CI — not a template to copy.

### Build it locally

```powershell
# one step: builds the app, finds Inno Setup, compiles, prints the SHA-256
.\scripts\build_installer.ps1
```

The script reads the version from `pubspec.yaml` and passes it to the compiler,
so the installer name and the packaged build cannot drift apart. Output:

```
build\installer\DevPilot-<version>-windows-x64-setup.exe
```

To package an existing build without recompiling:

```powershell
.\scripts\build_installer.ps1 -SkipBuild
```

Inno Setup 6 is required (`winget install --id JRSoftware.InnoSetup -e`). The
script reports where it found `ISCC.exe`, and fails with the install command if
it cannot find it at all.

### Build it without a Windows machine

The `Release` workflow (`.github/workflows/release.yml`) does the same thing on a
Windows runner. Either push a tag, or run it by hand:

```powershell
git tag v1.0.0
git push origin v1.0.0
```

A tag push publishes a GitHub release with the installer attached. A manual run
from the Actions tab only produces the installer as a workflow artifact, which is
how to check that packaging still works without shipping anything.

The workflow refuses to proceed if the tag disagrees with `pubspec.yaml`, or if
analysis, tests or the release build fail. There is no path that publishes an
installer built from untested code.

### What the installer does

| | |
| --- | --- |
| Scope | Per-user by default (`%LOCALAPPDATA%\Programs\DevPilot`), no UAC prompt |
| Machine-wide | Launch the installer as administrator to get `Program Files` |
| Requires | Windows 10 1809+ (build 17763), x64 |
| Adds to PATH | **Nothing** |
| Writes outside its own folder | Nothing, except the app's own `%LOCALAPPDATA%\DevPilot` at runtime |
| Uninstall | Settings → Apps, or the entry in the Start menu folder |

The installer does not modify the system PATH. DevPilot manages PATH entries
itself, with backups and confirmation, so an uninstaller that rewrote PATH would
fight the application's own consistency checks.

Uninstalling removes the program and its bundled `sqlite3.dll`, `flutter_windows.dll`
and asset data. It does **not** remove `%LOCALAPPDATA%\DevPilot` — that holds your
activity log, environment backups and project profiles. The uninstaller asks,
once, whether to delete it; the default answer is No. Tools installed through
winget, Chocolatey or Scoop are never touched.

### Signing

```powershell
signtool sign /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 `
  /a DevPilot-0.1.0-windows-x64-setup.exe
```

Sign the portable executable and the installer. Unsigned builds trigger
SmartScreen; that is expected for a self-signed development build and is called
out in the release notes rather than hidden.

---

## First run

1. The database is created and migrations run (v1 → v3). Nothing else happens
   automatically beyond the startup scan, which is read-only.
2. The startup scan probes every catalogue entry. It is sequential by design so
   the machine is not flooded with processes. Progress is visible in the top bar
   and can be cancelled by closing the window.
3. Open **Diagnostics** to see PATH health on your machine.
4. Open a category (for example **Languages → Python**) to install a version.

If a package manager you need is missing, install it from **Package Managers**;
DevPilot never assumes winget, Chocolatey or Scoop is present.

---

## Uninstall

**Portable:** close DevPilot, delete the folder, and optionally delete
`%LOCALAPPDATA%\DevPilot` to remove the database and managed tool folders.

**DevPilot-managed tools:** remove them from the tool's detail panel while the
application still has its database. The uninstaller only deletes folders inside
the DevPilot root; system-wide installs are left to their own uninstallers.

---

## Release checklist

Execute on a clean Windows 10 22H2 and Windows 11 machine before tagging.

- [ ] `flutter analyze` and `flutter test` pass on the release commit.
- [ ] `python3 scripts/validate_manifests.py` exits 0.
- [ ] CI `build-windows` job is green for the tag.
- [ ] Fresh install: app starts, database migrates, startup scan completes.
- [ ] Detection: at least three known-installed tools are detected with the
      correct version; an absent tool shows *not detected*.
- [ ] Install through winget end-to-end; verify the tool is detected afterwards.
- [ ] Install an archive-based tool with a published checksum; confirm the
      checksum is validated and a corrupted download is rejected.
- [ ] Version switch: install two versions, switch, confirm `where <tool>`
      resolves the new folder in a **new** terminal, switch back.
- [ ] PATH safety: add and remove an entry; restore a backup; confirm the
      previous value returns.
- [ ] System scope edit without elevation is refused with a clear message.
- [ ] Profile: create, activate, export, delete; import the export back.
- [ ] Diagnostics: at least one repair runs and is recorded in Activity Logs.
- [ ] Download centre: cancel a running job, retry a failed job.
- [ ] Restart the app mid-download; the job is marked failed, not "resumed".
- [ ] Update check path: an outdated tool is reported as having an update.
- [ ] Uninstall DevPilot-managed tool; folder and PATH entry are gone.
- [ ] Installer installs, launches, upgrades over a previous version, uninstalls.
- [ ] Uninstall offers to delete `%LOCALAPPDATA%\DevPilot` and defaults to No;
      choosing Yes removes it, choosing No leaves it intact.
- [ ] Portable build runs from a path containing spaces.
- [ ] Screenshots regenerated from the release build and committed to
      `docs/screenshots/` (create the folder with the first release).
- [ ] CHANGELOG updated; version bumped in `pubspec.yaml`. Nothing else needs
      the version: the installer reads it from there, and the release workflow
      fails if the tag disagrees.

Record the executed checklist (date, OS build, result) in the release notes. A
release without this record is a development snapshot.
