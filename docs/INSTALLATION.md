# Installation

DevPilot ships as a Windows x64 desktop application. Two forms are supported:
a portable folder and a per-machine installer.

> **Status note.** The build and packaging steps below are the documented,
> scripted release procedure for this repository. The Windows binaries are
> produced by the `build-windows` CI job and by the commands in this document;
> they are not committed to the repository. A release should only be published
> after the checklist at the end of this page has been executed on a clean
> Windows machine.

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

The repository is set up so an installer can be produced from the same release
build. Inno Setup 6 is required (`winget install JRSoftware.InnoSetup`).

`installer/devpilot.iss` (create this file when packaging a release):

```ini
#define AppName "DevPilot"
#define AppVersion "0.1.0"
#define AppPublisher "DevPilot contributors"
#define AppExeName "devpilot.exe"

[Setup]
AppId={{8E2D3C41-5B7A-4C0E-9F1D-DEVPILOT00001}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
OutputBaseFilename=DevPilot-{#AppVersion}-windows-x64-setup
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Launch {#AppName}"; Flags: nowait postinstall skipifsilent
```

Build:

```powershell
& "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\devpilot.iss
```

The installer does not modify the system PATH. DevPilot manages PATH entries
itself, with backups and confirmation, so an uninstaller that rewrote PATH would
fight the application's own consistency checks.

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
- [ ] Portable build runs from a path containing spaces.
- [ ] Screenshots regenerated from the release build and committed to
      `docs/screenshots/` (create the folder with the first release).
- [ ] CHANGELOG updated; version bumped in `pubspec.yaml` and the installer.

Record the executed checklist (date, OS build, result) in the release notes. A
release without this record is a development snapshot.
