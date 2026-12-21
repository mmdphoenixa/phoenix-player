; Phoenix Player installer (Inno Setup 6)
; Build: flutter build windows --release, then
;   "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\PhoenixPlayer.iss
; Output: dist\PhoenixPlayer-Setup-1.3.0.exe

#define MyAppName "Phoenix Player"
#define MyAppVersion "1.3.0"
#define MyAppPublisher "Phoenix Player"
#define MyAppExeName "PhoenixPlayer.exe"

[Setup]
AppId={{9F2C4A51-7E33-4D2B-9A1C-3E5B7D2F8A04}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={localappdata}\Programs\PhoenixPlayer
DefaultGroupName=Phoenix Player
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=PhoenixPlayer-Setup-1.3.0
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Phoenix Player"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\Phoenix Player"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Launch Phoenix Player"; Flags: nowait postinstall skipifsilent
