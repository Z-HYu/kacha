#define AppVersion "0.1.0"
[Setup]
AppId={{871598B4-75AE-46EC-A6A5-407431A60691}
AppName=Kacha
AppVersion={#AppVersion}
AppPublisher=Kacha
DefaultDirName={localappdata}\Programs\Kacha
DefaultGroupName=Kacha
OutputDir=..\dist
OutputBaseFilename=Kacha-Setup-x64
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
MinVersion=10.0.19044
UninstallDisplayIcon={app}\kacha.exe
CloseApplications=yes
RestartApplications=no
[Files]
Source: "..\apps\kacha\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\Kacha"; Filename: "{app}\kacha.exe"
Name: "{autodesktop}\Kacha"; Filename: "{app}\kacha.exe"; Tasks: desktopicon
[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"; Flags: unchecked
[Run]
Filename: "{app}\kacha.exe"; Description: "Launch Kacha"; Flags: nowait postinstall skipifsilent
[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "Kacha"; Flags: uninsdeletevalue
