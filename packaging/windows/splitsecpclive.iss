; splitsecpclive's Windows installer, built by the Desktop app workflow.
; Installs the prebuilt executable into the same per-user folder the app uses
; for its own first-start install (%LOCALAPPDATA%\splitsecpclive), with the same
; Start menu, desktop shortcut and Run entry, so both install paths and the
; winget manifest agree.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef BinDir
  #define BinDir "dist"
#endif

[Setup]
; A fresh AppId so this uninstall entry does not collide with any other installer.
AppId={{AC5C0396-EA8C-4F82-8171-489D8CFE3D9F}
AppName=splitsecpclive
AppVersion={#AppVersion}
AppVerName=splitsecpclive {#AppVersion}
AppPublisher=SplitSecPCLive
AppPublisherURL=https://github.com/splitsecpclive/desktop
AppSupportURL=https://github.com/splitsecpclive/desktop/issues
AppUpdatesURL=https://github.com/splitsecpclive/desktop/releases
VersionInfoVersion={#AppVersion}
VersionInfoCompany=SplitSecPCLive
VersionInfoDescription=splitsecpclive {#AppVersion} installer
VersionInfoProductName=splitsecpclive
DefaultDirName={localappdata}\splitsecpclive
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=no
SourceDir=..\..
OutputDir=dist
OutputBaseFilename=splitsecpclive-{#AppVersion}-windows-x86_64-setup
SetupIconFile=assets\icon.ico
UninstallDisplayIcon={app}\splitsecpclive.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "{#BinDir}\splitsecpclive-windows-x86_64.exe"; DestDir: "{app}"; DestName: "splitsecpclive.exe"; Flags: ignoreversion
Source: "README.md"; DestDir: "{app}\docs"; Flags: ignoreversion
Source: "LICENSE"; DestDir: "{app}\docs"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\splitsecpclive"; Filename: "{app}\splitsecpclive.exe"; WorkingDir: "{app}"; IconFilename: "{app}\splitsecpclive.exe"
Name: "{userdesktop}\splitsecpclive"; Filename: "{app}\splitsecpclive.exe"; WorkingDir: "{app}"; IconFilename: "{app}\splitsecpclive.exe"

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "splitsecpclive"; ValueData: """{app}\splitsecpclive.exe"""; Flags: uninsdeletevalue

[Run]
Filename: "{app}\splitsecpclive.exe"; Description: "Start splitsecpclive"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\splitsecpclive.exe"; Parameters: "--stop"; Flags: runhidden waituntilterminated; RunOnceId: "StopSplitSecPCLive"

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  // Stop a running copy before Setup overwrites the executable. The app's
  // --stop reads its pid file and kills the running process. If it is not
  // installed yet Exec simply fails and the install continues.
  Exec(ExpandConstant('{app}\splitsecpclive.exe'), '--stop', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Result := '';
end;
