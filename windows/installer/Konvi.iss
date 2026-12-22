; Konvi 1.0.0 — installer script for Inno Setup 6 (https://jrsoftware.org/isinfo.php)
; Build: double-click build-installer.bat (or open this file in Inno Setup and press Compile).
; Before building put ffmpeg.exe and ffprobe.exe into ..\bin (they are not stored in git).
; The finished installer appears in ..\..\dist
; © 2026 Bohdan K. — MIT License

#define AppName "Konvi"
#define AppVersion "1.0.0"
#define AppExe "Konvi.exe"
#define AppId "BohdanK.Konvi"

[Setup]
AppId={{6B1F2D84-3C7A-4E59-9A2E-5D0C8B7F4A13}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Bohdan K.
AppCopyright=© 2026 Bohdan K.
VersionInfoVersion=1.0.0.0
VersionInfoCompany=Bohdan K.
VersionInfoCopyright=© 2026 Bohdan K.
VersionInfoProductName={#AppName}
VersionInfoProductVersion=1.0.0.0
VersionInfoDescription={#AppName} Setup
LicenseFile=..\..\LICENSE
; install for the current user only — no administrator prompt
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
DefaultDirName={autopf}\Konvi
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
UsePreviousAppDir=yes
; bundled ffmpeg is 64-bit; Windows 7 SP1 or newer
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
MinVersion=6.1sp1
OutputDir=..\..\dist
OutputBaseFilename=Konvi-{#AppVersion}-setup
SetupIconFile=..\bin\konvi.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName} {#AppVersion}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
; ask for the installer language; the same language becomes the program language
ShowLanguageDialog=yes
UsePreviousLanguage=no

[Languages]
Name: "uk"; MessagesFile: "compiler:Languages\Ukrainian.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "pl"; MessagesFile: "compiler:Languages\Polish.isl"

[CustomMessages]
uk.AppComment=Конвертер відео H.265 → H.264
en.AppComment=H.265 → H.264 video converter
pl.AppComment=Konwerter wideo H.265 → H.264
uk.ReadMe=Прочитай мене
en.ReadMe=Read me
pl.ReadMe=Przeczytaj mnie

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\{#AppExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.txt"; DestDir: "{app}"; Flags: ignoreversion isreadme
Source: "..\..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion
Source: "..\..\THIRD-PARTY-NOTICES.md"; DestDir: "{app}"; DestName: "THIRD-PARTY-NOTICES.txt"; Flags: ignoreversion
Source: "..\bin\convert.ps1"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\bin\kit.cs"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\bin\konvi.ico"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\bin\safe-start.bat"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\bin\ffmpeg.exe"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\bin\ffprobe.exe"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\bin\ffmpeg-LICENSE.txt"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "..\lang\*.json"; DestDir: "{app}\lang"; Flags: ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"; Comment: "{cm:AppComment}"; AppUserModelID: "{#AppId}"
Name: "{group}\{cm:ReadMe}"; Filename: "{app}\README.txt"
Name: "{group}\{cm:UninstallProgram,{#AppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"; Tasks: desktopicon; Comment: "{cm:AppComment}"; AppUserModelID: "{#AppId}"

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; files the program creates itself (the user's converted videos are never touched)
Type: files; Name: "{app}\settings.json"
Type: files; Name: "{app}\lang\default.txt"
Type: filesandordirs; Name: "{app}\logs"
Type: files; Name: "{userappdata}\Konvi\kit-*.dll"
Type: files; Name: "{userappdata}\Konvi\queue.txt"
Type: files; Name: "{userappdata}\Konvi\active-tmp.txt"
Type: filesandordirs; Name: "{userappdata}\Konvi\logs"
Type: filesandordirs; Name: "{%TEMP}\Konvi-thumbs"

[Code]
// The language picked in the installer becomes the program's first-run language.
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    SaveStringToFile(ExpandConstant('{app}\lang\default.txt'), ActiveLanguage, False);
end;
