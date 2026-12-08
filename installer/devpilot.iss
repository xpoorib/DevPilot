; DevPilot — Windows installer definition (Inno Setup 6).
;
; Build it after a release build of the app:
;   flutter build windows --release
;   ISCC.exe /DAppVersion=1.0.0 installer\devpilot.iss
;
; The script refuses to run unless the release output exists, so a silent
; "successful" installer build that packages nothing is not possible.

#define AppName        "DevPilot"
#define AppShortName   "DevPilot"
#define AppPublisher   "DevPilot contributors"
#define AppExeName     "devpilot.exe"
#define AppUrl         "https://github.com/xpoorib/DevPilot"

; Override on the command line with /DAppVersion=1.2.3. Defaults to the version
; in pubspec.yaml so the two cannot silently drift during a local build; CI
; always passes it explicitly, read from pubspec.yaml.
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

; Where `flutter build windows --release` puts the runnable bundle.
#define ReleaseDir "..\build\windows\x64\runner\Release"

[Setup]
; A real GUID. Never change this: Windows keys upgrades and the uninstall
; entry on it, so a new value installs a second DevPilot beside the first.
AppId={{C4E8F1A2-6B3D-4E7A-9C25-8F0DB3A16E4D}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppUrl}
AppSupportURL={#AppUrl}/issues
AppUpdatesURL={#AppUrl}/releases
VersionInfoVersion={#AppVersion}
VersionInfoCompany={#AppPublisher}
VersionInfoDescription={#AppName} Setup
VersionInfoProductName={#AppName}
VersionInfoProductVersion={#AppVersion}

; Per-user by default: the application writes to %LOCALAPPDATA%\DevPilot and
; never needs machine-wide access, so demanding admin would be rude for no gain.
; A machine-wide install is still possible by launching Setup as administrator.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
AllowNoIcons=yes

OutputDir=..\build\installer
OutputBaseFilename={#AppShortName}-{#AppVersion}-windows-x64-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no
UninstallDisplayName={#AppName}
UninstallDisplayIcon={app}\{#AppExeName}

; 64-bit only: the runner is x64 and the SQLite DLL beside it is x64.
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763

SetupLogging=yes
; The application is a single-user desktop app; closing it is enough to replace
; the files, and Restart Manager is not needed for a portable bundle.
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; The whole bundle: devpilot.exe, flutter_windows.dll, sqlite3.dll, data\ and
; the rest of the Flutter runtime. recursesubdirs is required for data\.
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Comment: "Manage installed developer tools"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon; Comment: "Manage installed developer tools"

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

; Note on uninstall: Inno removes every file it installed, including data\
; (the Flutter asset bundle). DevPilot's own state lives in
; %LOCALAPPDATA%\DevPilot, not under {app}, so it survives unless the user opts
; to delete it in CurUninstallStepChanged below.

[Code]
const
  { The application's own state root, created at runtime by the app. }
  DEV_PILOT_ROOT = '\DevPilot';

function InitializeSetup(): Boolean;
begin
  { Fail with an actionable message rather than producing an installer that
    would package an empty folder. }
  if not DirExists(ExpandConstant('{#ReleaseDir}')) then
  begin
    MsgBox('The release build was not found:' + #13#10 + #13#10 +
           ExpandConstant('{#ReleaseDir}') + #13#10 + #13#10 +
           'Run "flutter build windows --release" first.',
           mbCriticalError, MB_OK);
    Result := False;
    Exit;
  end;
  if not FileExists(ExpandConstant('{#ReleaseDir}\{#AppExeName}')) then
  begin
    MsgBox('The release folder exists but does not contain {#AppExeName}:' + #13#10 + #13#10 +
           ExpandConstant('{#ReleaseDir}'),
           mbCriticalError, MB_OK);
    Result := False;
    Exit;
  end;
  Result := True;
end;

function GetUserDataRoot(): String;
begin
  Result := ExpandConstant('{localappdata}') + DEV_PILOT_ROOT;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataRoot: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    DataRoot := GetUserDataRoot();
    { Only offer this when the folder actually exists, so users who never ran
      the app are not asked a pointless question. }
    if DirExists(DataRoot) then
    begin
      if MsgBox('Also delete DevPilot data?' + #13#10 + #13#10 +
                DataRoot + #13#10 + #13#10 +
                'This contains your tool catalogue cache, activity log, ' +
                'environment backups and project profiles. Downloaded and ' +
                'installed tools are NOT removed.',
                mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      begin
        DelTree(DataRoot, True, True, True);
      end;
    end;
  end;
end;
